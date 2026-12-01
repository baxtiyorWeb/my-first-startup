import { NextRequest, NextResponse } from "next/server";
import { enforceAdminGuard } from "@/server/common/admin-guard";
import { errorResponse } from "@/server/common/response";
import { AppError } from "@/server/common/errors";
import { isValidUuid } from "@/server/common/security";
import {
  listAccountDeletionRequests,
  resolveAccountDeletionRequest,
} from "@/server/modules/account-deletion/account-deletion.service";

export async function GET(req: NextRequest) {
  const guardResponse = await enforceAdminGuard(req);
  if (guardResponse) return guardResponse;

  try {
    const { searchParams } = new URL(req.url);
    const limit = Math.min(Math.max(Number(searchParams.get("limit") || 100), 1), 200);
    const offset = Math.max(Number(searchParams.get("offset") || 0), 0);

    const requests = await listAccountDeletionRequests(limit, offset);

    return NextResponse.json({
      success: true,
      data: { requests, total: requests.length },
    });
  } catch (error) {
    return errorResponse(error);
  }
}

export async function POST(req: NextRequest) {
  const guardResponse = await enforceAdminGuard(req);
  if (guardResponse) return guardResponse;

  try {
    const body = await req.json().catch(() => ({}));
    const requestId = typeof body.id === "string" ? body.id : "";
    const action = body.action === "reject" ? "reject" : "approve";

    if (!requestId || !isValidUuid(requestId)) {
      throw AppError.badRequest("So'rov ID si noto'g'ri");
    }

    const result = await resolveAccountDeletionRequest(
      requestId,
      action,
      typeof body.adminNote === "string" ? body.adminNote : null
    );

    return NextResponse.json({ success: true, message: result.message });
  } catch (error) {
    return errorResponse(error);
  }
}
