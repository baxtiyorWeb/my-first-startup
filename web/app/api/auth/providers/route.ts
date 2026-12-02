import { NextResponse } from "next/server";
import { AuthProvidersService } from "@/server/modules/auth/auth-providers.service";
import { errorResponse } from "@/server/common/response";

export const dynamic = "force-dynamic";

/**
 * GET /api/auth/providers
 * Public login provider discovery (never leaks secrets).
 */
export async function GET() {
  try {
    const data = await AuthProvidersService.getPublicAuthProviders();
    return NextResponse.json(
      { success: true, data },
      {
        status: 200,
        headers: { "Cache-Control": "no-store, max-age=0" },
      }
    );
  } catch (error) {
    return errorResponse(error);
  }
}
