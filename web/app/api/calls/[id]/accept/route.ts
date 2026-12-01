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

/** POST /api/calls/[id]/accept — callee answers and receives a media token. */
export async function POST(req: NextRequest, context: RouteContext) {
  try {
    const authUser = await requireAuth(req);
    enforceRateLimit(`call_accept:${authUser.userId}`, 20, 60);

    const { id } = await context.params;
    if (!isValidUuid(id)) throw AppError.notFound("Qo‘ng‘iroq topilmadi");

    const result = await CallsService.acceptCall(authUser.userId, id);
    return successResponse(result);
  } catch (err) {
    return errorResponse(err);
  }
}
