import { type NextRequest } from "next/server";
import { enforceAdminGuard } from "@/server/common/admin-guard";
import { requireAuth } from "@/server/common/auth-guard";
import { AppError } from "@/server/common/errors";
import { errorResponse, successResponse } from "@/server/common/response";
import {
  AppReleaseService,
  UpdateMobileReleaseSchema,
} from "@/server/modules/app-release/app-release.service";

export const dynamic = "force-dynamic";

/**
 * GET /api/admin/app-release
 * Returns mobile app release announcement configuration for Admin Panel.
 */
export async function GET(req: NextRequest) {
  const guardResponse = await enforceAdminGuard(req);
  if (guardResponse) return guardResponse;

  try {
    const release = await AppReleaseService.getReleaseConfig();
    return successResponse(release);
  } catch (error) {
    return errorResponse(error);
  }
}

/**
 * PATCH /api/admin/app-release
 * Saves and publishes mobile app update announcement configuration.
 */
export async function PATCH(req: NextRequest) {
  const guardResponse = await enforceAdminGuard(req);
  if (guardResponse) return guardResponse;

  try {
    const body = await req.json().catch(() => ({}));
    const parsed = UpdateMobileReleaseSchema.safeParse(body);
    if (!parsed.success) {
      const firstIssue = parsed.error.issues[0]?.message;
      throw AppError.validation(firstIssue || "Noto‘g‘ri versiya ma’lumoti");
    }

    const adminUser = await requireAuth(req).catch(() => null);
    const updated = await AppReleaseService.updateReleaseConfig(
      parsed.data,
      adminUser?.userId ?? null
    );

    return successResponse({
      ...updated,
      message: updated.enabled
        ? `v${updated.latestVersion} (${updated.latestBuildNumber}) yangilanish e'loni saqlandi va faollashtirildi`
        : "Ilova yangilanishi sozlamalari saqlandi (hozircha o‘chiq)",
    });
  } catch (error) {
    return errorResponse(error);
  }
}
