import { NextRequest } from "next/server";
import { requireAuth } from "@/server/common/auth-guard";
import { CallsService } from "@/server/modules/calls/calls.service";
import { successResponse, errorResponse } from "@/server/common/response";
import { AppError } from "@/server/common/errors";
import { isValidUuid } from "@/server/common/security";

export const dynamic = "force-dynamic";

interface RouteContext {
  params: Promise<{ id: string }>;
}

/** GET /api/calls/[id] — single call state for a participant. */
export async function GET(req: NextRequest, context: RouteContext) {
  try {
    const authUser = await requireAuth(req);
    const { id } = await context.params;
    if (!isValidUuid(id)) throw AppError.notFound("Qo‘ng‘iroq topilmadi");

    const call = await CallsService.getCall(authUser.userId, id);
    return successResponse({ call });
  } catch (err) {
    return errorResponse(err);
  }
}
