import { NextRequest } from "next/server";
import { z } from "zod";
import { requireAuth } from "@/server/common/auth-guard";
import {
  MessagesService,
  ALLOWED_REACTION_EMOJIS,
} from "@/server/modules/messages/messages.service";
import { successResponse, errorResponse } from "@/server/common/response";
import { AppError } from "@/server/common/errors";
import { enforceRateLimit } from "@/server/common/rate-limiter";
import { isValidUuid } from "@/server/common/security";

export const dynamic = "force-dynamic";

interface RouteContext {
  params: Promise<{ id: string; messageId: string }>;
}

const ReactionSchema = z.object({
  emoji: z.string().min(1).max(16),
});

/**
 * POST /api/messages/conversations/[id]/messages/[messageId]/reactions
 * Toggle the caller's reaction on a message.
 */
export async function POST(req: NextRequest, context: RouteContext) {
  try {
    const authUser = await requireAuth(req);
    enforceRateLimit(`dm_reaction:${authUser.userId}`, 60, 60);

    const { id: conversationId, messageId } = await context.params;
    if (!isValidUuid(conversationId) || !isValidUuid(messageId)) {
      throw AppError.badRequest("Suhbat yoki xabar ID si noto‘g‘ri");
    }

    const body = await req.json().catch(() => ({}));
    const parsed = ReactionSchema.safeParse(body);
    if (!parsed.success) {
      throw AppError.validation("Reaksiya emoji talab qilinadi");
    }

    if (!ALLOWED_REACTION_EMOJIS.includes(parsed.data.emoji)) {
      throw AppError.badRequest("Bu reaksiyaga ruxsat berilmagan");
    }

    const reactions = await MessagesService.toggleReaction(
      authUser.userId,
      conversationId,
      messageId,
      parsed.data.emoji
    );

    return successResponse({ reactions });
  } catch (err) {
    return errorResponse(err);
  }
}
