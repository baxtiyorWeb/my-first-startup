import { eq, and, or, isNull, sql } from "drizzle-orm";
import { db } from "@/server/db";
import {
  comments,
  posts,
  users,
  commentLikes,
  userBlocks,
} from "@/server/db/schema";
import { AppError } from "@/server/common/errors";
import { sanitizeRichContent } from "@/server/common/sanitizer";
import { isValidUuid } from "@/server/common/security";
import { triggerNotification } from "@/server/modules/notifications/notifications.service";
import { assertCanAccessPost } from "@/server/modules/posts/post-feed.service";
import { buildCommentTree } from "./comment-tree";
import type { CommentItemResponse } from "./comment-tree";

export { buildCommentTree } from "./comment-tree";
export type { CommentItemResponse } from "./comment-tree";

/**
 * Get all comments for a post organized in nested reply trees (bounded to 500)
 */
export async function getCommentsForPost(
  postId: string,
  currentUserId?: string
): Promise<CommentItemResponse[]> {
  if (!isValidUuid(postId)) {
    throw AppError.notFound("Post topilmadi");
  }

  try {
    await assertCanAccessPost(postId, currentUserId);

    const safeViewerId = isValidUuid(currentUserId) ? currentUserId : undefined;

    const rows = await db
      .select({
        id: comments.id,
        postId: comments.postId,
        parentId: comments.parentId,
        content: comments.content,
        likesCount: comments.likesCount,
        createdAt: comments.createdAt,
        authorId: users.id,
        authorName: users.name,
        authorHandle: users.handle,
        authorRole: users.role,
        authorAvatarUrl: users.avatarUrl,
        authorVerified: users.verified,
        isLiked: safeViewerId
          ? sql<boolean>`EXISTS(SELECT 1 FROM ${commentLikes} WHERE ${commentLikes.commentId} = ${comments.id} AND ${commentLikes.userId} = ${safeViewerId}::uuid)`
          : sql<boolean>`false`,
      })
      .from(comments)
      .innerJoin(users, eq(comments.authorId, users.id))
      .where(
        and(
          eq(comments.postId, postId),
          isNull(comments.deletedAt),
          eq(users.isDeactivated, false)
        )
      )
      .orderBy(comments.createdAt)
      .limit(500);

    return buildCommentTree(rows);
  } catch (err) {
    if (err instanceof AppError) throw err;
    console.error("[COMMENTS] Error fetching comments for post:", err);
    throw AppError.internal("Izohlarni yuklashda xatolik yuz berdi");
  }
}

/**
 * Add a comment or a reply to a comment
 */
export async function addComment(
  postId: string,
  userId: string,
  content: string,
  parentId?: string
): Promise<CommentItemResponse> {
  if (!isValidUuid(postId)) {
    throw AppError.notFound("Post topilmadi");
  }
  if (parentId && !isValidUuid(parentId)) {
    throw AppError.badRequest("Javob yozilayotgan izoh ID si noto‘g‘ri");
  }

  const sanitized = sanitizeRichContent(content);
  if (sanitized.length < 2) {
    throw AppError.validation("Izoh matni juda qisqa");
  }

  try {
    const targetPost = await assertCanAccessPost(postId, userId);

    let parentAuthorId: string | null = null;
    if (parentId) {
      const [parent] = await db
        .select({ id: comments.id, postId: comments.postId, authorId: comments.authorId })
        .from(comments)
        .where(and(eq(comments.id, parentId), isNull(comments.deletedAt)))
        .limit(1);

      if (!parent || parent.postId !== postId) {
        throw AppError.badRequest("Javob yozilayotgan izoh topilmadi");
      }
      parentAuthorId = parent.authorId;

      if (parentAuthorId !== userId) {
        const [parentBlock] = await db
          .select({ blockerId: userBlocks.blockerId })
          .from(userBlocks)
          .where(
            or(
              and(eq(userBlocks.blockerId, parentAuthorId), eq(userBlocks.blockedId, userId)),
              and(eq(userBlocks.blockerId, userId), eq(userBlocks.blockedId, parentAuthorId))
            )
          )
          .limit(1);

        if (parentBlock) {
          throw AppError.forbidden("Bloklangan foydalanuvchining izohiga javob yozish taqiqlangan");
        }
      }
    }

    let insertedComment: { id: string; createdAt: Date };
    await db.transaction(async (tx) => {
      const [ins] = await tx
        .insert(comments)
        .values({
          postId,
          authorId: userId,
          parentId: parentId || null,
          content: sanitized,
          likesCount: 0,
        })
        .returning({ id: comments.id, createdAt: comments.createdAt });

      await tx
        .update(posts)
        .set({ commentsCount: sql`${posts.commentsCount} + 1` })
        .where(eq(posts.id, postId));

      insertedComment = ins;
    });

    const [author] = await db
      .select({
        id: users.id,
        name: users.name,
        handle: users.handle,
        role: users.role,
        avatarUrl: users.avatarUrl,
        verified: users.verified,
      })
      .from(users)
      .where(eq(users.id, userId))
      .limit(1);

    if (parentId && parentAuthorId) {
      triggerNotification({
        recipientId: parentAuthorId,
        actorId: userId,
        type: "reply",
        targetId: insertedComment!.id,
        targetType: "comment",
        title: "Yangi javob",
        message: `${author.name} izohingizga javob qaytardi: "${sanitized.slice(0, 50)}"`,
        link: `/dashboard/posts/${postId}`,
      }).catch(() => null);
    } else if (targetPost.authorId !== userId) {
      triggerNotification({
        recipientId: targetPost.authorId,
        actorId: userId,
        type: "comment",
        targetId: insertedComment!.id,
        targetType: "comment",
        title: "Yangi izoh",
        message: `${author.name} postingizga izoh qoldirdi: "${sanitized.slice(0, 50)}"`,
        link: `/dashboard/posts/${postId}`,
      }).catch(() => null);
    }

    return {
      id: insertedComment!.id,
      postId,
      parentId,
      content: sanitized,
      likesCount: 0,
      isLiked: false,
      createdAt: insertedComment!.createdAt.toISOString(),
      author: {
        id: author.id,
        name: author.name,
        handle: author.handle,
        role: author.role,
        avatarUrl: author.avatarUrl,
        verified: author.verified,
      },
    };
  } catch (err) {
    if (err instanceof AppError) throw err;
    console.error("[COMMENTS] Error adding comment:", err);
    throw AppError.internal("Izohni saqlashda xatolik yuz berdi");
  }
}

/**
 * Atomic, race-safe like toggle on a comment
 */
export async function toggleCommentLike(
  commentId: string,
  userId: string
): Promise<{ isLiked: boolean; likesCount: number }> {
  if (!isValidUuid(commentId)) {
    throw AppError.notFound("Izoh topilmadi");
  }

  try {
    const [commentRow] = await db
      .select({ id: comments.id, postId: comments.postId })
      .from(comments)
      .where(and(eq(comments.id, commentId), isNull(comments.deletedAt)))
      .limit(1);

    if (!commentRow) {
      throw AppError.notFound("Izoh topilmadi");
    }

    await assertCanAccessPost(commentRow.postId, userId);

    return await db.transaction(async (tx) => {
      const [current] = await tx
        .select({ likesCount: comments.likesCount })
        .from(comments)
        .where(eq(comments.id, commentId))
        .limit(1);

      const deleted = await tx
        .delete(commentLikes)
        .where(and(eq(commentLikes.commentId, commentId), eq(commentLikes.userId, userId)))
        .returning({ commentId: commentLikes.commentId });

      if (deleted.length > 0) {
        const [updated] = await tx
          .update(comments)
          .set({ likesCount: sql`GREATEST(0, ${comments.likesCount} - 1)` })
          .where(eq(comments.id, commentId))
          .returning({ count: comments.likesCount });

        return {
          isLiked: false,
          likesCount: updated?.count ?? Math.max(0, (current?.likesCount ?? 1) - 1),
        };
      }

      const inserted = await tx
        .insert(commentLikes)
        .values({ commentId, userId })
        .onConflictDoNothing({ target: [commentLikes.commentId, commentLikes.userId] })
        .returning({ commentId: commentLikes.commentId });

      if (inserted.length > 0) {
        const [updated] = await tx
          .update(comments)
          .set({ likesCount: sql`${comments.likesCount} + 1` })
          .where(eq(comments.id, commentId))
          .returning({ count: comments.likesCount });

        return {
          isLiked: true,
          likesCount: updated?.count ?? (current?.likesCount ?? 0) + 1,
        };
      }

      return { isLiked: true, likesCount: current?.likesCount ?? 1 };
    });
  } catch (err) {
    if (err instanceof AppError) throw err;
    console.error("[COMMENTS] Error toggling comment like:", err);
    throw AppError.internal("Izohga like bosishda xatolik yuz berdi");
  }
}
