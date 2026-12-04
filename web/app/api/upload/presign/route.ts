import crypto from "crypto";
import { type NextRequest } from "next/server";
import { z } from "zod";
import { requireAuth } from "@/server/common/auth-guard";
import { enforceRateLimit } from "@/server/common/rate-limiter";
import { UploadPolicyService } from "@/server/modules/media/upload-policy.service";
import { successResponse, errorResponse } from "@/server/common/response";
import { AppError } from "@/server/common/errors";

export const dynamic = "force-dynamic";

const ALLOWED_VIDEO_MIMES = new Set([
  "video/mp4",
  "video/quicktime",
  "video/webm",
]);

const PresignSchema = z.object({
  fileName: z.string().trim().min(1).max(255),
  mimeType: z.string().trim().min(1).max(100),
  fileSizeBytes: z.number().finite().positive(),
  folder: z.string().trim().max(64).optional(),
  durationSeconds: z.number().finite().nonnegative().optional(),
});

/**
 * POST /api/upload/presign
 * Authorizes a user against UploadPolicyService and issues a short-lived signed
 * Direct-to-Bunny Stream TUS session (bypassing Vercel's 4.5MB payload cap)
 * when Bunny Stream is configured, or falls back to /api/upload.
 */
export async function POST(req: NextRequest) {
  try {
    const authUser = await requireAuth(req);
    enforceRateLimit(`upload:${authUser.userId}`, 30, 600);

    const body = await req.json().catch(() => ({}));
    const parsed = PresignSchema.safeParse(body);
    if (!parsed.success) {
      throw AppError.validation(
        "Fayl ma’lumotlari yaroqsiz",
        parsed.error.issues.map((e) => ({
          field: String(e.path[0] ?? ""),
          issue: e.message,
        }))
      );
    }

    const { fileName, mimeType, fileSizeBytes, folder } = parsed.data;
    const rawMime = mimeType.toLowerCase();
    const normalizedMime = rawMime === "video/x-m4v" ? "video/mp4" : rawMime;
    const policy = await UploadPolicyService.assertCanUpload(authUser, fileSizeBytes);

    if (!ALLOWED_VIDEO_MIMES.has(normalizedMime) || !policy.supportsDirectVideoUpload) {
      return successResponse({
        strategy: "proxy",
        endpoint: "/api/upload",
        policy,
        presignError: !ALLOWED_VIDEO_MIMES.has(normalizedMime)
          ? "Video formati Direct TUS uchun mos emas"
          : "Bunny Stream konfiguratsiyasi (BUNNY_VIDEO_*) serverda to‘liq sozlanmagan",
      });
    }

    const libraryId = (process.env.BUNNY_VIDEO_LIBRARY_ID || "").trim();
    const apiKey = (process.env.BUNNY_VIDEO_API_KEY || "").trim();
    const streamCdn = (process.env.BUNNY_CDN_HOSTNAME || "").trim().replace(/\/$/, "");

    const cleanTitle =
      fileName
        .replace(/\.[^/.]+$/, "")
        .replace(/[^a-zA-Z0-9._\-\s]/g, "_")
        .trim()
        .slice(0, 180) || `Video-${Date.now()}`;

    const createRes = await fetch(
      `https://video.bunnycdn.com/library/${libraryId}/videos`,
      {
        method: "POST",
        headers: {
          AccessKey: apiKey,
          "Content-Type": "application/json",
          Accept: "application/json",
        },
        body: JSON.stringify({ title: cleanTitle }),
        signal: AbortSignal.timeout(15_000),
      }
    );

    if (!createRes.ok) {
      const errText = await createRes.text().catch(() => "");
      console.warn(
        `[UPLOAD PRESIGN] Bunny Stream video init failed (${createRes.status}): ${errText.slice(0, 200)}`
      );
      return successResponse({
        strategy: "proxy",
        endpoint: "/api/upload",
        policy,
        presignError: `Bunny Stream video yaratib bo‘lmadi (HTTP ${createRes.status})`,
      });
    }

    const created = (await createRes.json().catch(() => ({}))) as { guid?: string };
    const videoId = created.guid?.trim();
    if (!videoId) {
      throw AppError.internal("Video identifikatori yaratilmadi");
    }

    const expireUnix = Math.floor(Date.now() / 1000) + 3600;
    const signature = crypto
      .createHash("sha256")
      .update(`${libraryId}${apiKey}${expireUnix}${videoId}`)
      .digest("hex");

    const url = `https://${streamCdn}/${videoId}/playlist.m3u8?lib=${encodeURIComponent(libraryId)}`;
    const thumbnailUrl = `https://${streamCdn}/${videoId}/thumbnail.jpg`;

    return successResponse({
      strategy: "bunny_tus",
      tusEndpoint: "https://video.bunnycdn.com/tusupload",
      headers: {
        AuthorizationSignature: signature,
        AuthorizationExpire: String(expireUnix),
        VideoId: videoId,
        LibraryId: libraryId,
      },
      videoId,
      libraryId,
      url,
      thumbnailUrl,
      folder: folder || "videos",
      policy,
    });
  } catch (error) {
    return errorResponse(error);
  }
}
