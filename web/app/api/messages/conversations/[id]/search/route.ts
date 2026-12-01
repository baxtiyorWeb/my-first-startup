import { NextRequest } from "next/server";
import { requireAuth } from "@/server/common/auth-guard";
import { MessagesService } from "@/server/modules/messages/messages.service";
import { successResponse, errorResponse } from "@/server/common/response";
import { AppError } from "@/server/common/errors";
import { enforceRateLimit } from "@/server/common/rate-limiter";
import { isValidUuid } from "@/server/common/security";

export const dynamic = "force-dynamic";

interface RouteContext {
  params: Promise<{ id: string }>;
}

/**
 * GET /api/messages/conversations/[id]/search?q=...&limit=30
 */
export async function GET(req: NextRequest, context: RouteContext) {
  try {
    const authUser = await requireAuth(req);
    enforceRateLimit(`dm_search:${authUser.userId}`, 30, 60);

    const { id: conversationId } = await context.params;
    if (!isValidUuid(conversationId)) {
      throw AppError.badRequest("Suhbat ID si noto‘g‘ri");
    }

    const { searchParams } = new URL(req.url);
    const query = searchParams.get("q")?.trim() ?? "";
    if (query.length < 2) {
      return successResponse({ messages: [] });
    }

    const rawLimit = parseInt(searchParams.get("limit") || "30", 10);
    const limit = Math.min(Math.max(Number.isFinite(rawLimit) ? rawLimit : 30, 1), 50);

    const messages = await MessagesService.searchMessages(
      authUser.userId,
      conversationId,
      query,
      limit
    );

    return successResponse({ messages });
  } catch (err) {
    return errorResponse(err);
  }
}
