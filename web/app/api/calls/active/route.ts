import { NextRequest } from "next/server";
import { requireAuth } from "@/server/common/auth-guard";
import { CallsService } from "@/server/modules/calls/calls.service";
import { successResponse, errorResponse } from "@/server/common/response";

export const dynamic = "force-dynamic";

/**
 * GET /api/calls/active
 * Authoritative state used after a push notification or app resume. Push data
 * is never trusted as authorization, only as a hint to fetch this endpoint.
 */
export async function GET(req: NextRequest) {
  try {
    const authUser = await requireAuth(req);
    const call = await CallsService.getActiveCall(authUser.userId);
    return successResponse({ call });
  } catch (err) {
    return errorResponse(err);
  }
}
