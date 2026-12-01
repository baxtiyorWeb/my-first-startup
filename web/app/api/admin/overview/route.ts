import { NextRequest } from "next/server";
import { botService } from "@/server/bot-engine/bot-service";
import { enforceAdminGuard } from "@/server/common/admin-guard";
import { errorResponse, successResponse } from "@/server/common/response";

export async function GET(req: NextRequest) {
  const guardResponse = await enforceAdminGuard(req);
  if (guardResponse) return guardResponse;
  try {
    const stats = await botService.getOverviewStats();
    return successResponse(stats);
  } catch (error) {
    return errorResponse(error);
  }
}
