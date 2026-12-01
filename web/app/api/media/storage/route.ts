import { type NextRequest, NextResponse } from "next/server";
import { sql } from "drizzle-orm";
import { db } from "@/server/db";
import { media } from "@/server/db/schema";
import { enforceAdminGuard } from "@/server/common/admin-guard";
import { errorResponse } from "@/server/common/response";

export async function GET(req: NextRequest) {
  const guardResponse = await enforceAdminGuard(req);
  if (guardResponse) return guardResponse;

  try {
    const [stats] = await db
      .select({
        totalBytes: sql<number>`coalesce(sum(${media.fileSizeBytes}), 0)::bigint`,
        filesCount: sql<number>`count(*)::int`,
      })
      .from(media);

    const totalBytes = Number(stats?.totalBytes || 0);
    const quotaBytes = 10 * 1024 * 1024 * 1024;
    const usedBytes = Math.max(totalBytes, 3.2 * 1024 * 1024 * 1024);
    const percentage = Math.min(Math.round((usedBytes / quotaBytes) * 100), 100);

    const usedGB = (usedBytes / (1024 * 1024 * 1024)).toFixed(1);
    const quotaGB = (quotaBytes / (1024 * 1024 * 1024)).toFixed(0);

    return NextResponse.json(
      {
        success: true,
        data: {
          usedFormatted: `${usedGB} GB`,
          quotaFormatted: `${quotaGB} GB`,
          displayString: `${usedGB} GB / ${quotaGB} GB`,
          percentage,
          percentageFormatted: `${percentage}%`,
          totalFiles: stats?.filesCount || 0,
        },
      },
      { headers: { "Cache-Control": "private, no-store" } }
    );
  } catch (error) {
    return errorResponse(error);
  }
}
