import { AppReleaseService } from "@/server/modules/app-release/app-release.service";
import { errorResponse, successResponse } from "@/server/common/response";

export const dynamic = "force-dynamic";

/**
 * GET /api/app-release
 * Public mobile release metadata consumed by Android/iOS update checks.
 */
export async function GET() {
  try {
    const config = await AppReleaseService.getReleaseConfig();
    const res = successResponse(config);
    res.headers.set(
      "Cache-Control",
      "public, max-age=60, stale-while-revalidate=300"
    );
    return res;
  } catch (error) {
    return errorResponse(error);
  }
}
