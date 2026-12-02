import { NextResponse, type NextRequest } from "next/server";
import { requireAuth } from "@/server/common/auth-guard";
import { UploadPolicyService } from "@/server/modules/media/upload-policy.service";
import { errorResponse } from "@/server/common/response";

export const dynamic = "force-dynamic";

/**
 * GET /api/upload/policy
 * Returns the authenticated user's exact upload quota and strategy
 * ("unlimited" for VIP allowlisted emails, 60 MB standard for everyone else).
 */
export async function GET(req: NextRequest) {
  try {
    const authUser = await requireAuth(req);
    const policy = await UploadPolicyService.getPolicyForUser(authUser);
    return NextResponse.json(
      { success: true, data: policy },
      {
        status: 200,
        headers: { "Cache-Control": "no-store, max-age=0" },
      }
    );
  } catch (error) {
    return errorResponse(error);
  }
}
