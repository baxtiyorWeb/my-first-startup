import { NextRequest, NextResponse } from "next/server";
import { eq } from "drizzle-orm";
import { db } from "@/server/db";
import { posts } from "@/server/db/schema";
import { enforceAdminGuard } from "@/server/common/admin-guard";
import { errorResponse } from "@/server/common/response";
import { AppError } from "@/server/common/errors";
import { sanitizeRichContent } from "@/server/common/sanitizer";
import { htmlToDocument } from "@/lib/rich-text/document";
import { isSafeHttpUrl, isValidUuid } from "@/server/common/security";
import { invalidateFeedCaches } from "@/server/common/server-cache";

export async function PATCH(
  req: NextRequest,
  { params }: { params: Promise<{ id: string }> }
) {
  const guardResponse = await enforceAdminGuard(req);
  if (guardResponse) return guardResponse;
  try {
    const { id } = await params;
    if (!isValidUuid(id)) {
      throw AppError.badRequest("Post ID si noto‘g‘ri");
    }

    const body = await req.json().catch(() => ({}));
    const updateData: Partial<typeof posts.$inferInsert> = {};

    if (typeof body.title === "string") {
      updateData.title = body.title.trim();
    }
    if (typeof body.content === "string") {
      const sanitized = sanitizeRichContent(body.content);
      updateData.content = sanitized;
      updateData.contentDoc = htmlToDocument(sanitized) as unknown as Record<
        string,
        unknown
      >;
    }
    if (typeof body.postType === "string") {
      updateData.postType = body.postType.trim();
    }
    if (Array.isArray(body.mediaUrls)) {
      const safeMedia = body.mediaUrls
        .filter((u: unknown): u is string => typeof u === "string")
        .filter((u: string) => isSafeHttpUrl(u, { allowRelative: true }));
      updateData.mediaUrls = safeMedia.slice(0, 10);
    }
    if (typeof body.projectUrl === "string") {
      const trimmed = body.projectUrl.trim();
      if (trimmed === "" || isSafeHttpUrl(trimmed, { allowRelative: false })) {
        updateData.projectUrl = trimmed || null;
      } else {
        throw AppError.validation("Noto‘g‘ri loyiha havolasi");
      }
    }

    if (Object.keys(updateData).length === 0) {
      throw AppError.badRequest("Yangilanish uchun ma'lumot berilmadi");
    }

    updateData.updatedAt = new Date();

    const [updated] = await db
      .update(posts)
      .set(updateData)
      .where(eq(posts.id, id))
      .returning();

    if (!updated) {
      throw AppError.notFound("Post topilmadi");
    }

    invalidateFeedCaches();

    return NextResponse.json({
      success: true,
      message: "Post muvaffaqiyatli yangilandi",
      data: updated,
    });
  } catch (error) {
    return errorResponse(error);
  }
}

export async function DELETE(
  req: NextRequest,
  { params }: { params: Promise<{ id: string }> }
) {
  const guardResponse = await enforceAdminGuard(req);
  if (guardResponse) return guardResponse;
  try {
    const { id } = await params;
    if (!isValidUuid(id)) {
      throw AppError.badRequest("Post ID si noto‘g‘ri");
    }

    await db.delete(posts).where(eq(posts.id, id));
    invalidateFeedCaches();

    return NextResponse.json({
      success: true,
      message: "Post o'chirildi",
    });
  } catch (error) {
    return errorResponse(error);
  }
}
