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
  params: Promise<{ id: string; messageId: string }>;
}

const ForwardSchema = z.object({
  conversationIds: z.array(z.string().uuid()).min(1).max(5),
});

/**
 * POST /api/messages/conversations/[id]/messages/[messageId]/forward
 * Forward one message into up to five conversations the caller belongs to.
 */
export async function POST(req: NextRequest, context: RouteContext) {
  try {
    const authUser = await requireAuth(req);
    enforceRateLimit(`dm_forward:${authUser.userId}`, 10, 60);

    const { id: conversationId, messageId } = await context.params;
    if (!isValidUuid(conversationId) || !isValidUuid(messageId)) {
      throw AppError.badRequest("Suhbat yoki xabar ID si noto‘g‘ri");
    }

    const body = await req.json().catch(() => ({}));
    const parsed = ForwardSchema.safeParse(body);
    if (!parsed.success) {
      throw AppError.validation(
        parsed.error.issues[0]?.message || "Yo‘naltirish ma’lumotlari noto‘g‘ri"
      );
    }

    const result = await MessagesService.forwardMessage(
      authUser.userId,
      conversationId,
      messageId,
      parsed.data.conversationIds
    );

    return successResponse(result, undefined, 201);
  } catch (err) {
    return errorResponse(err);
  }
}
