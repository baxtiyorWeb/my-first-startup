import { NextRequest } from "next/server";
import { requireAuth } from "@/server/common/auth-guard";
import { CallsService } from "@/server/modules/calls/calls.service";
import { successResponse, errorResponse } from "@/server/common/response";
import { AppError } from "@/server/common/errors";
import { enforceRateLimit } from "@/server/common/rate-limiter";
import { isValidUuid } from "@/server/common/security";

export const dynamic = "force-dynamic";

interface RouteContext {
  params: Promise<{ id: string }>;
}

/** POST /api/calls/[id]/cancel — caller cancels a still-ringing call. */
export async function POST(req: NextRequest, context: RouteContext) {
  try {
    const authUser = await requireAuth(req);
    enforceRateLimit(`call_cancel:${authUser.userId}`, 20, 60);

    const { id } = await context.params;
    if (!isValidUuid(id)) throw AppError.notFound("Qo‘ng‘iroq topilmadi");

    const call = await CallsService.cancelCall(authUser.userId, id);
    return successResponse({ call });
  } catch (err) {
    return errorResponse(err);
  }
}
