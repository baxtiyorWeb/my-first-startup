import { type NextRequest } from "next/server";
import { requireAuth } from "@/server/common/auth-guard";
import { toggleFollow } from "@/server/modules/users/users.service";
import { successResponse, errorResponse } from "@/server/common/response";
import { enforceRateLimit } from "@/server/common/rate-limiter";

export async function POST(
  req: NextRequest,
  { params }: { params: Promise<{ handle: string }> }
) {
  try {
    const authUser = await requireAuth(req);
    enforceRateLimit(`follow:${authUser.userId}`, 40, 60);
    const { handle } = await params;
    const decodedHandle = decodeURIComponent(handle);

    const result = await toggleFollow(decodedHandle, authUser.userId);
    return successResponse(result);
  } catch (error) {
    return errorResponse(error);
  }
}
