import { type NextRequest } from "next/server";
import { searchContent } from "@/server/modules/search/search.service";
import { successResponse, errorResponse } from "@/server/common/response";
import { enforceRateLimit } from "@/server/common/rate-limiter";
import { getClientIp } from "@/server/common/security";
import type { SearchCategory } from "@/types/social";

export async function GET(req: NextRequest) {
  try {
    const ip = getClientIp(req);
    enforceRateLimit(`search:ip:${ip}`, 60, 60);

    const q = req.nextUrl.searchParams.get("q") || "";
    const rawLimit = Number(req.nextUrl.searchParams.get("limit")) || 20;
    const limit = Math.min(Math.max(rawLimit, 1), 50);
    const rawCategory = req.nextUrl.searchParams.get("category") || "all";
    const category: SearchCategory =
      rawCategory === "user" || rawCategory === "post" ? rawCategory : "all";

    const results = await searchContent(q, limit, category);
    return successResponse(results);
  } catch (error) {
    return errorResponse(error);
  }
}
