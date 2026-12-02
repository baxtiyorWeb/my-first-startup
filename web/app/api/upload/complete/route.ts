import { type NextRequest } from "next/server";
import { z } from "zod";
import { requireAuth } from "@/server/common/auth-guard";
import { UploadPolicyService } from "@/server/modules/media/upload-policy.service";
import { isShortVideoDuration } from "@/server/common/video-metadata";
import { db } from "@/server/db";
import { media } from "@/server/db/schema";
import { successResponse, errorResponse } from "@/server/common/response";
import { AppError } from "@/server/common/errors";

export const dynamic = "force-dynamic";

const CompleteSchema = z.object({
  videoId: z.string().trim().min(1).max(128),
  fileName: z.string().trim().min(1).max(255),
  mimeType: z.string().trim().min(1).max(100),
  fileSizeBytes: z.number().finite().positive(),
  folder: z.string().trim().max(64).optional(),
  durationSeconds: z.number().finite().nonnegative().optional(),
});

/**
 * POST /api/upload/complete
 * Finalizes a Direct-to-Bunny Stream TUS upload in PostgreSQL and returns
 * the canonical UploadResult consumed by Web and Mobile post/chat forms.
 */
export async function POST(req: NextRequest) {
  try {
    const authUser = await requireAuth(req);
    const body = await req.json().catch(() => ({}));
    const parsed = CompleteSchema.safeParse(body);
    if (!parsed.success) {
      throw AppError.validation("Yuklashni yakunlash ma’lumotlari yaroqsiz");
    }

    const { videoId, fileName, mimeType, fileSizeBytes, durationSeconds } = parsed.data;
    await UploadPolicyService.assertCanUpload(authUser, fileSizeBytes);

    const libraryId = (process.env.BUNNY_VIDEO_LIBRARY_ID || "").trim();
    const apiKey = (process.env.BUNNY_VIDEO_API_KEY || "").trim();
    const streamCdn = (process.env.BUNNY_CDN_HOSTNAME || "").trim().replace(/\/$/, "");
    if (!libraryId || !apiKey || !streamCdn) {
      throw AppError.internal("Bunny Stream konfiguratsiyasi to‘liq emas");
    }

    // Read Bunny Stream metadata if ready (gives exact duration once header processed).
    let resolvedDuration: number | null =
      typeof durationSeconds === "number" && durationSeconds > 0
        ? Math.round(durationSeconds)
        : null;

    try {
      const infoRes = await fetch(
        `https://video.bunnycdn.com/library/${libraryId}/videos/${encodeURIComponent(videoId)}`,
        {
          headers: { AccessKey: apiKey, Accept: "application/json" },
          signal: AbortSignal.timeout(8_000),
        }
      );
      if (infoRes.status === 404) {
        throw AppError.notFound("Video Bunny Stream xotirasida topilmadi");
      }
      if (infoRes.ok) {
        const info = (await infoRes.json().catch(() => ({}))) as { length?: number };
        if (typeof info.length === "number" && info.length > 0) {
          resolvedDuration = Math.round(info.length);
        }
      }
    } catch (err) {
      if (err instanceof AppError) throw err;
    }

    const isShort = isShortVideoDuration(resolvedDuration);
    const url = `https://${streamCdn}/${videoId}/playlist.m3u8?lib=${encodeURIComponent(libraryId)}`;
    const thumbnailUrl = `https://${streamCdn}/${videoId}/thumbnail.jpg`;
    const ext = (fileName.split(".").pop() || "mp4").toUpperCase().slice(0, 10);

    await db
      .insert(media)
      .values({
        title: fileName.slice(0, 255),
        mediaType: "video",
        url,
        thumbnailUrl,
        storagePath: `stream:${videoId}`,
        mimeType,
        fileExtension: ext,
        fileSizeBytes: Math.round(fileSizeBytes),
        durationSeconds: resolvedDuration,
        bunnyVideoId: videoId,
        collectionName: isShort ? "shorts" : parsed.data.folder || "videos",
        uploadedBy: authUser.userId,
      })
      .catch((err) => {
        console.warn("[UPLOAD COMPLETE] Could not persist media metadata row:", err);
      });

    return successResponse({
      url,
      path: `stream:${videoId}`,
      fileName,
      size: Math.round(fileSizeBytes),
      mimeType,
      mediaType: "video",
      durationSeconds: resolvedDuration,
      isShort,
      thumbnailUrl,
    });
  } catch (error) {
    return errorResponse(error);
  }
}
