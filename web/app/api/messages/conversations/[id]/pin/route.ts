import { NextRequest } from "next/server";
import { z } from "zod";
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

const PinSchema = z.object({
  messageId: z.string().uuid("Noto‘g‘ri messageId"),
});

/**
 * POST /api/messages/conversations/[id]/pin
 */
export async function POST(req: NextRequest, context: RouteContext) {
  try {
    const authUser = await requireAuth(req);
    enforceRateLimit(`dm_pin:${authUser.userId}`, 20, 60);

    const { id: conversationId } = await context.params;
    if (!isValidUuid(conversationId)) {
      throw AppError.badRequest("Suhbat ID si noto‘g‘ri");
    }

    const body = await req.json().catch(() => ({}));
    const parsed = PinSchema.safeParse(body);
    if (!parsed.success) {
      throw AppError.validation("messageId talab qilinadi");
    }

    const result = await MessagesService.setPinnedMessage(
      authUser.userId,
      conversationId,
      parsed.data.messageId
    );

    return successResponse(result);
  } catch (err) {
    return errorResponse(err);
  }
}

/**
 * DELETE /api/messages/conversations/[id]/pin
 */
export async function DELETE(req: NextRequest, context: RouteContext) {
  try {
    const authUser = await requireAuth(req);
    enforceRateLimit(`dm_pin:${authUser.userId}`, 20, 60);

    const { id: conversationId } = await context.params;
    if (!isValidUuid(conversationId)) {
      throw AppError.badRequest("Suhbat ID si noto‘g‘ri");
    }

    const result = await MessagesService.setPinnedMessage(
      authUser.userId,
      conversationId,
      null
    );

    return successResponse(result);
  } catch (err) {
    return errorResponse(err);
  }
}
