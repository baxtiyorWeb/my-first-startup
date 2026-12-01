import { NextRequest, NextResponse } from "next/server";
import { eq, desc, ilike, or, and, sql } from "drizzle-orm";
import { db } from "@/server/db";
import { users } from "@/server/db/schema";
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

    const conditions = [];

    if (filter === "real") {
      conditions.push(eq(users.isBot, false));
    } else if (filter === "bots") {
      conditions.push(eq(users.isBot, true));
    }

    if (search) {
      const escaped = escapeLikePattern(search);
      const searchCondition = or(
        ilike(users.name, `%${escaped}%`),
        ilike(users.handle, `%${escaped}%`),
        ilike(users.email, `%${escaped}%`),
        ilike(users.role, `%${escaped}%`)
      );
      if (searchCondition) {
        conditions.push(searchCondition);
      }
    }

    const whereClause = conditions.length > 0 ? and(...conditions) : undefined;

    const userList = await db
      .select({
        id: users.id,
        name: users.name,
        handle: users.handle,
        email: users.email,
        phone: users.phone,
        role: users.role,
        bio: users.bio,
        avatarUrl: users.avatarUrl,
        isBot: users.isBot,
        botPersona: users.botPersona,
        verified: users.verified,
        isDeactivated: users.isDeactivated,
        createdAt: users.createdAt,
        postsCount: sql<number>`(SELECT count(*)::int FROM posts WHERE posts.author_id = users.id AND posts.deleted_at IS NULL)`,
      })
      .from(users)
      .where(whereClause)
      .orderBy(desc(users.createdAt))
      .limit(limit)
      .offset(offset);

    const [totalRes] = await db
      .select({ count: sql<number>`count(*)::int` })
      .from(users)
      .where(whereClause);

    const [countsRes] = await db
      .select({
        total: sql<number>`count(*)::int`,
        real: sql<number>`count(*) filter (where is_bot = false)::int`,
        bots: sql<number>`count(*) filter (where is_bot = true)::int`,
      })
      .from(users);

    return NextResponse.json({
      success: true,
      data: {
        users: userList,
        total: totalRes?.count || 0,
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
