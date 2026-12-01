import { NextRequest, NextResponse } from "next/server";
import { desc, eq, inArray, sql } from "drizzle-orm";
import { db } from "@/server/db";
import {
  reports,
  users,
  posts,
  comments,
  messages,
  communityMessages,
  userSessions,
} from "@/server/db/schema";
import { enforceAdminGuard } from "@/server/common/admin-guard";
import { errorResponse } from "@/server/common/response";
import { AppError } from "@/server/common/errors";
import { isValidUuid } from "@/server/common/security";
import { invalidateAuthCache, invalidateFeedCaches } from "@/server/common/server-cache";
import { realtimeHub } from "@/server/modules/messages/realtime-hub";
import { setUserSuspended } from "@/server/common/user-security-columns";

export async function GET(req: NextRequest) {
  const guardResponse = await enforceAdminGuard(req);
  if (guardResponse) return guardResponse;
  try {
    const { searchParams } = new URL(req.url);
    const limit = Math.min(Math.max(Number(searchParams.get("limit") || 50), 1), 100);
    const offset = Math.max(Number(searchParams.get("offset") || 0), 0);

    const [reportRows, countResult] = await Promise.all([
      db
        .select({
          id: reports.id,
          targetId: reports.targetId,
          targetType: reports.targetType,
          reason: reports.reason,
          context: reports.context,
          createdAt: reports.createdAt,
          reporter: {
            id: users.id,
            name: users.name,
            handle: users.handle,
            avatarUrl: users.avatarUrl,
          },
        })
        .from(reports)
        .leftJoin(users, eq(reports.reporterId, users.id))
        .orderBy(desc(reports.createdAt))
        .limit(limit)
        .offset(offset),
      db.select({ total: sql<number>`count(*)::int` }).from(reports),
    ]);

    const postIds: string[] = [];
    const commentIds: string[] = [];
    const userIds: string[] = [];
    const messageIds: string[] = [];
    const communityMsgIds: string[] = [];

    for (const r of reportRows) {
      if (!isValidUuid(r.targetId)) continue;
      if (r.targetType === "post") postIds.push(r.targetId);
      else if (r.targetType === "comment") commentIds.push(r.targetId);
      else if (r.targetType === "user") userIds.push(r.targetId);
      else if (r.targetType === "message") messageIds.push(r.targetId);
      else if (r.targetType === "community_message") communityMsgIds.push(r.targetId);
    }

    // Batch target enrichment queries (at most 5 queries instead of N)
    const [postRows, commentRows, userRows, messageRows, communityMsgRows] = await Promise.all([
      postIds.length > 0
        ? db
            .select({
              id: posts.id,
              title: posts.title,
              content: posts.content,
              authorName: users.name,
            })
            .from(posts)
            .leftJoin(users, eq(posts.authorId, users.id))
            .where(inArray(posts.id, postIds))
        : Promise.resolve([]),
      commentIds.length > 0
        ? db
            .select({
              id: comments.id,
              content: comments.content,
              authorName: users.name,
            })
            .from(comments)
            .leftJoin(users, eq(comments.authorId, users.id))
            .where(inArray(comments.id, commentIds))
        : Promise.resolve([]),
      userIds.length > 0
        ? db
            .select({
              id: users.id,
              name: users.name,
              handle: users.handle,
              role: users.role,
            })
            .from(users)
            .where(inArray(users.id, userIds))
        : Promise.resolve([]),
      messageIds.length > 0
        ? db
            .select({
              id: messages.id,
              content: messages.content,
              authorName: users.name,
            })
            .from(messages)
            .leftJoin(users, eq(messages.senderId, users.id))
            .where(inArray(messages.id, messageIds))
        : Promise.resolve([]),
      communityMsgIds.length > 0
        ? db
            .select({
              id: communityMessages.id,
              content: communityMessages.content,
              authorName: users.name,
              deletedAt: communityMessages.deletedAt,
            })
            .from(communityMessages)
            .leftJoin(users, eq(communityMessages.senderId, users.id))
            .where(inArray(communityMessages.id, communityMsgIds))
        : Promise.resolve([]),
    ]);

    const postMap = new Map(postRows.map((p) => [p.id, p]));
    const commentMap = new Map(commentRows.map((c) => [c.id, c]));
    const userMap = new Map(userRows.map((u) => [u.id, u]));
    const messageMap = new Map(messageRows.map((m) => [m.id, m]));
    const commMap = new Map(communityMsgRows.map((cm) => [cm.id, cm]));

    const enriched = reportRows.map((rep) => {
      let targetSnippet: string | null = null;
      let targetAuthor: string | null = null;

      if (rep.targetType === "post") {
        const postRow = postMap.get(rep.targetId);
        if (postRow) {
          targetSnippet = postRow.title || postRow.content.slice(0, 120);
          targetAuthor = postRow.authorName;
        }
      } else if (rep.targetType === "comment") {
        const commRow = commentMap.get(rep.targetId);
        if (commRow) {
          targetSnippet = commRow.content.slice(0, 120);
          targetAuthor = commRow.authorName;
        }
      } else if (rep.targetType === "user") {
        const userRow = userMap.get(rep.targetId);
        if (userRow) {
          targetSnippet = `@${userRow.handle} — ${userRow.name} (${userRow.role})`;
          targetAuthor = userRow.name;
        }
      } else if (rep.targetType === "message") {
        const msgRow = messageMap.get(rep.targetId);
        if (msgRow) {
          targetSnippet = msgRow.content.slice(0, 140);
          targetAuthor = msgRow.authorName;
        }
      } else if (rep.targetType === "community_message") {
        const commMsgRow = commMap.get(rep.targetId);
        if (commMsgRow && !commMsgRow.deletedAt) {
          targetSnippet = commMsgRow.content.trim()
            ? commMsgRow.content.slice(0, 140)
            : "[Media/fayl xabari]";
          targetAuthor = commMsgRow.authorName;
        }
      }

      return {
        ...rep,
        targetSnippet,
        targetAuthor,
      };
    });

    return NextResponse.json({
      success: true,
      data: {
        reports: enriched,
        total: countResult[0]?.total || 0,
      },
    });
  } catch (error) {
    return errorResponse(error);
  }
}

export async function DELETE(req: NextRequest) {
  const guardResponse = await enforceAdminGuard(req);
  if (guardResponse) return guardResponse;
  try {
    const { searchParams } = new URL(req.url);
    const reportId = searchParams.get("id");
    const action = searchParams.get("action") || "dismiss";

    if (!reportId || !isValidUuid(reportId)) {
      throw AppError.badRequest("Hisobot ID si noto‘g‘ri");
    }

    const [existingReport] = await db
      .select()
      .from(reports)
      .where(eq(reports.id, reportId))
      .limit(1);

    if (!existingReport) {
      throw AppError.notFound("Hisobot topilmadi");
    }

    let suspendedUserId: string | null = null;

    await db.transaction(async (tx) => {
      if (action === "delete_content") {
        if (existingReport.targetType === "post") {
          await tx.delete(posts).where(eq(posts.id, existingReport.targetId));
          invalidateFeedCaches();
        } else if (existingReport.targetType === "comment") {
          const [deletedComment] = await tx
            .delete(comments)
            .where(eq(comments.id, existingReport.targetId))
            .returning({ postId: comments.postId });
          if (deletedComment?.postId) {
            await tx
              .update(posts)
              .set({ commentsCount: sql`GREATEST(0, ${posts.commentsCount} - 1)` })
              .where(eq(posts.id, deletedComment.postId));
          }
        } else if (existingReport.targetType === "message") {
          await tx.delete(messages).where(eq(messages.id, existingReport.targetId));
        } else if (existingReport.targetType === "community_message") {
          await tx
            .update(communityMessages)
            .set({
              content: "",
              attachments: [],
              deletedAt: new Date(),
              updatedAt: new Date(),
            })
            .where(eq(communityMessages.id, existingReport.targetId));
        }
      } else if (action === "suspend_user") {
        let targetUserId: string | null = null;
        if (existingReport.targetType === "user") {
          targetUserId = existingReport.targetId;
        } else if (existingReport.targetType === "post") {
          const [row] = await tx
            .select({ authorId: posts.authorId })
            .from(posts)
            .where(eq(posts.id, existingReport.targetId))
            .limit(1);
          targetUserId = row?.authorId ?? null;
        } else if (existingReport.targetType === "comment") {
          const [row] = await tx
            .select({ authorId: comments.authorId })
            .from(comments)
            .where(eq(comments.id, existingReport.targetId))
            .limit(1);
          targetUserId = row?.authorId ?? null;
        } else if (existingReport.targetType === "message") {
          const [row] = await tx
            .select({ senderId: messages.senderId })
            .from(messages)
            .where(eq(messages.id, existingReport.targetId))
            .limit(1);
          targetUserId = row?.senderId ?? null;
        } else if (existingReport.targetType === "community_message") {
          const [row] = await tx
            .select({ senderId: communityMessages.senderId })
            .from(communityMessages)
            .where(eq(communityMessages.id, existingReport.targetId))
            .limit(1);
          targetUserId = row?.senderId ?? null;
        }

        if (targetUserId) {
          await tx
            .update(users)
            .set({ isDeactivated: true, updatedAt: new Date() })
            .where(eq(users.id, targetUserId));
          await tx.delete(userSessions).where(eq(userSessions.userId, targetUserId));
          suspendedUserId = targetUserId;
        }
      }

      await tx.delete(reports).where(eq(reports.id, reportId));
    });

    if (suspendedUserId) {
      await setUserSuspended(suspendedUserId, true, existingReport.reason);
      invalidateAuthCache(suspendedUserId);
      realtimeHub.forceUserOffline(suspendedUserId);
    }

    return NextResponse.json({
      success: true,
      message:
        action === "delete_content"
          ? "Kontent va shikoyat muvaffaqiyatli o'chirildi"
          : action === "suspend_user"
            ? "Foydalanuvchi bloklandi va shikoyat yopildi"
            : "Shikoyat ko'rib chiqildi va yopildi",
    });
  } catch (error) {
    return errorResponse(error);
  }
}
