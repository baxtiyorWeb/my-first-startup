import { NextRequest, NextResponse } from "next/server";
import { eq, desc, ilike, or, and, isNull, sql } from "drizzle-orm";
import { db } from "@/server/db";
import { posts, users } from "@/server/db/schema";
import { enforceAdminGuard } from "@/server/common/admin-guard";
import { errorResponse } from "@/server/common/response";
import { escapeLikePattern } from "@/server/common/security";

export async function GET(req: NextRequest) {
  const guardResponse = await enforceAdminGuard(req);
  if (guardResponse) return guardResponse;
  try {
    const { searchParams } = new URL(req.url);
    const filter = searchParams.get("filter") || "all"; // 'all' | 'real' | 'bots'
    const search = searchParams.get("q")?.trim() || "";
    const limit = Math.min(Math.max(Number(searchParams.get("limit") || 50), 1), 100);
    const offset = Math.max(Number(searchParams.get("offset") || 0), 0);

    const conditions = [isNull(posts.deletedAt)];

    if (filter === "real") {
      conditions.push(eq(users.isBot, false));
    } else if (filter === "bots") {
      conditions.push(eq(users.isBot, true));
    }

    if (search) {
      const escaped = escapeLikePattern(search);
      const searchCondition = or(
        ilike(posts.title, `%${escaped}%`),
        ilike(posts.content, `%${escaped}%`),
        ilike(users.name, `%${escaped}%`),
        ilike(users.handle, `%${escaped}%`)
      );
      if (searchCondition) {
        conditions.push(searchCondition);
      }
    }

    const whereClause = conditions.length > 0 ? and(...conditions) : undefined;

    const postList = await db
      .select({
        id: posts.id,
        slug: posts.slug,
        title: posts.title,
        content: posts.content,
        postType: posts.postType,
        contentKind: posts.contentKind,
        status: posts.status,
        isIndexable: posts.isIndexable,
        locale: posts.locale,
        likesCount: posts.likesCount,
        commentsCount: posts.commentsCount,
        viewsCount: posts.viewsCount,
        createdAt: posts.createdAt,
        author: {
          id: users.id,
          name: users.name,
          handle: users.handle,
          avatarUrl: users.avatarUrl,
          isBot: users.isBot,
        },
      })
      .from(posts)
      .innerJoin(users, eq(posts.authorId, users.id))
      .where(whereClause)
      .orderBy(desc(posts.createdAt))
      .limit(limit)
      .offset(offset);

    const [countsRes] = await db
      .select({
        total: sql<number>`count(*)::int`,
        real: sql<number>`count(*) filter (where ${users.isBot} = false)::int`,
        bots: sql<number>`count(*) filter (where ${users.isBot} = true)::int`,
      })
      .from(posts)
      .innerJoin(users, eq(posts.authorId, users.id))
      .where(isNull(posts.deletedAt));

    return NextResponse.json({
      success: true,
      data: {
        posts: postList,
        counts: {
          total: countsRes?.total || 0,
          real: countsRes?.real || 0,
          bots: countsRes?.bots || 0,
        },
      },
    });
  } catch (error) {
    return errorResponse(error);
  }
}
