import { type NextRequest } from "next/server";
import { z } from "zod";
import { enforceAdminGuard } from "@/server/common/admin-guard";
import { requireAuth } from "@/server/common/auth-guard";
import { AuthProvidersService } from "@/server/modules/auth/auth-providers.service";
import { AppError } from "@/server/common/errors";
import { errorResponse, successResponse } from "@/server/common/response";

export const dynamic = "force-dynamic";

const UpdateAuthProvidersSchema = z.object({
  yulemdoEnabled: z.boolean(),
});

/**
 * GET /api/admin/auth-providers
 * Returns persisted toggle state + non-secret config status for Admin Panel.
 */
export async function GET(req: NextRequest) {
  const guardResponse = await enforceAdminGuard(req);
  if (guardResponse) return guardResponse;

  try {
    const data = await AuthProvidersService.getAdminAuthProviders();
    return successResponse(data);
  } catch (error) {
    return errorResponse(error);
  }
}

/**
 * PATCH /api/admin/auth-providers
 * Persists Admin ON/OFF toggle for Yulemdo OAuth login across Web and Mobile.
 */
export async function PATCH(req: NextRequest) {
  const guardResponse = await enforceAdminGuard(req);
  if (guardResponse) return guardResponse;

  try {
    const body = await req.json().catch(() => ({}));
    const parsed = UpdateAuthProvidersSchema.safeParse(body);
    if (!parsed.success) {
      throw AppError.validation("Noto‘g‘ri so‘rov ma’lumoti");
    }

    const adminUser = await requireAuth(req).catch(() => null);
    const updated = await AuthProvidersService.setYulemdoEnabled(
      parsed.data.yulemdoEnabled,
      adminUser?.userId ?? null
    );

    return successResponse({
      ...updated,
      message: parsed.data.yulemdoEnabled
        ? "Yulemdo orqali kirish yoqildi"
        : "Yulemdo orqali kirish o‘chirildi",
    });
  } catch (error) {
    return errorResponse(error);
  }
}
