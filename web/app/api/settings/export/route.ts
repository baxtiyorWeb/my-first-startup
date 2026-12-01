import { type NextRequest, NextResponse } from "next/server";
import { requireAuth } from "@/server/common/auth-guard";
import { errorResponse } from "@/server/common/response";
import { AppError } from "@/server/common/errors";
import { enforceRateLimit } from "@/server/common/rate-limiter";
import { db } from "@/server/db";
import { users, posts, comments } from "@/server/db/schema";
import { desc, eq } from "drizzle-orm";

const MAX_EXPORT_ITEMS = 5000;

export async function GET(req: NextRequest) {
  try {
    const authUser = await requireAuth(req);
    enforceRateLimit(`gdpr_export:${authUser.userId}`, 3, 3600);

    const [[userProfile], userPosts, userComments] = await Promise.all([
      db
        .select({
          id: users.id,
          name: users.name,
          handle: users.handle,
          email: users.email,
          phone: users.phone,
          role: users.role,
          bio: users.bio,
          location: users.location,
          website: users.website,
          socialLinks: users.socialLinks,
          avatarUrl: users.avatarUrl,
          coverPhotoUrl: users.coverPhotoUrl,
          createdAt: users.createdAt,
        })
        .from(users)
        .where(eq(users.id, authUser.userId))
        .limit(1),
      db
        .select({
          id: posts.id,
          title: posts.title,
          content: posts.content,
          postType: posts.postType,
          mediaUrls: posts.mediaUrls,
          createdAt: posts.createdAt,
        })
        .from(posts)
        .where(eq(posts.authorId, authUser.userId))
        .orderBy(desc(posts.createdAt))
        .limit(MAX_EXPORT_ITEMS),
      db
        .select({
          id: comments.id,
          postId: comments.postId,
          content: comments.content,
          createdAt: comments.createdAt,
        })
        .from(comments)
        .where(eq(comments.authorId, authUser.userId))
        .orderBy(desc(comments.createdAt))
        .limit(MAX_EXPORT_ITEMS),
    ]);

    if (!userProfile) {
      throw AppError.notFound("Foydalanuvchi topilmadi");
    }

    const exportArchive = {
      exportDate: new Date().toISOString(),
      platform: "Go-getters (GDPR Export)",
      profile: userProfile,
      postsCount: userPosts.length,
      posts: userPosts,
      commentsCount: userComments.length,
      comments: userComments,
    };

    const safeHandle =
      userProfile.handle.replace(/^@/, "").replace(/[^a-zA-Z0-9_-]/g, "") || "user";
    const jsonString = JSON.stringify(exportArchive, null, 2);

    return new NextResponse(jsonString, {
      status: 200,
      headers: {
        "Content-Type": "application/json; charset=utf-8",
        "Content-Disposition": `attachment; filename="gogetters-archive-${safeHandle}.json"`,
        "Cache-Control": "private, no-store",
      },
    });
  } catch (error) {
    return errorResponse(error);
  }
}
