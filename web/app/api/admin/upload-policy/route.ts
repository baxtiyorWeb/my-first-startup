import { type NextRequest } from "next/server";
import { enforceAdminGuard } from "@/server/common/admin-guard";
import { UploadPolicyService } from "@/server/modules/media/upload-policy.service";
import { successResponse, errorResponse } from "@/server/common/response";

export const dynamic = "force-dynamic";

/**
 * GET /api/admin/upload-policy
 * Exposes standard quota (60 MB), allowlisted unlimited emails, and Direct TUS readiness to Admin Panel.
 */
export async function GET(req: NextRequest) {
  const guardResponse = await enforceAdminGuard(req);
  if (guardResponse) return guardResponse;

  try {
    const summary = await UploadPolicyService.getAdminSummary();
    return successResponse(summary);
  } catch (error) {
    return errorResponse(error);
  }
}
