import { NextRequest } from "next/server";
import { z } from "zod";
import { requireAuth } from "@/server/common/auth-guard";
import { CallsService } from "@/server/modules/calls/calls.service";
import { successResponse, errorResponse } from "@/server/common/response";
import { AppError } from "@/server/common/errors";
import { enforceRateLimit } from "@/server/common/rate-limiter";

export const dynamic = "force-dynamic";

const StartCallSchema = z.object({
  conversationId: z.string().uuid("Noto‘g‘ri conversationId"),
  type: z.enum(["audio", "video"]),
});

/** GET /api/calls — paginated call history for the signed-in user. */
export async function GET(req: NextRequest) {
  try {
    const authUser = await requireAuth(req);
    const url = new URL(req.url);
    const limitRaw = Number(url.searchParams.get("limit"));
    const cursor = url.searchParams.get("cursor") || undefined;
    const result = await CallsService.getHistory(authUser.userId, {
      limit: Number.isFinite(limitRaw) && limitRaw > 0 ? limitRaw : undefined,
      cursor,
    });
    return successResponse(result);
  } catch (err) {
    return errorResponse(err);
  }
}

/** POST /api/calls — create a 1:1 audio/video call and issue the caller token. */
export async function POST(req: NextRequest) {
  try {
    const authUser = await requireAuth(req);
    enforceRateLimit(`call_start:${authUser.userId}`, 6, 60);

    const body = await req.json().catch(() => ({}));
    const parsed = StartCallSchema.safeParse(body);
    if (!parsed.success) {
      throw AppError.validation(
        parsed.error.issues[0]?.message || "Qo‘ng‘iroq ma’lumotlari noto‘g‘ri"
      );
    }

    const result = await CallsService.startCall(authUser.userId, parsed.data);
    return successResponse(result);
  } catch (err) {
    return errorResponse(err);
  }
}
