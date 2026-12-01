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

const EditMessageSchema = z.object({
  content: z.string().min(1, "Xabar matni bo‘sh bo‘lishi mumkin emas").max(4000),
});

async function resolveIds(context: RouteContext) {
  const { id: conversationId, messageId } = await context.params;
  if (!isValidUuid(conversationId) || !isValidUuid(messageId)) {
    throw AppError.badRequest("Suhbat yoki xabar ID si noto‘g‘ri");
  }
  return { conversationId, messageId };
}

/**
 * PATCH /api/messages/conversations/[id]/messages/[messageId]
 * Edit an own message.
 */
export async function PATCH(req: NextRequest, context: RouteContext) {
  try {
    const authUser = await requireAuth(req);
    enforceRateLimit(`dm_edit:${authUser.userId}`, 30, 60);

    const { conversationId, messageId } = await resolveIds(context);
    const body = await req.json().catch(() => ({}));
    const parsed = EditMessageSchema.safeParse(body);

    if (!parsed.success) {
      throw AppError.validation(
        parsed.error.issues[0]?.message || "Xabar matni noto‘g‘ri"
      );
    }

    const message = await MessagesService.editMessage(
      authUser.userId,
      conversationId,
      messageId,
      parsed.data.content
    );

    return successResponse({ message });
  } catch (err) {
    return errorResponse(err);
  }
}

/**
 * DELETE /api/messages/conversations/[id]/messages/[messageId]
 * Soft-delete an own message.
 */
export async function DELETE(req: NextRequest, context: RouteContext) {
  try {
    const authUser = await requireAuth(req);
    enforceRateLimit(`dm_delete:${authUser.userId}`, 30, 60);

    const { conversationId, messageId } = await resolveIds(context);
    const result = await MessagesService.deleteMessage(
      authUser.userId,
      conversationId,
      messageId
    );

    return successResponse(result);
  } catch (err) {
    return errorResponse(err);
  }
}
