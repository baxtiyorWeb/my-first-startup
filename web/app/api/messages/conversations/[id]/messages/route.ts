import { NextRequest } from "next/server";
import { z } from "zod";
import { requireAuth } from "@/server/common/auth-guard";
import { MessagesService } from "@/server/modules/messages/messages.service";
import { successResponse, errorResponse } from "@/server/common/response";
import { AppError } from "@/server/common/errors";
import { enforceRateLimit } from "@/server/common/rate-limiter";
import { isSafeHttpUrl, isValidUuid } from "@/server/common/security";

export const dynamic = "force-dynamic";

interface RouteContext {
  params: Promise<{ id: string }>;
}

const SendMessageSchema = z.object({
  content: z.string().max(4000).optional().default(""),
  clientMessageId: z.string().max(64).optional(),
  replyToId: z.string().uuid("Noto‘g‘ri replyToId").optional().nullable(),
  messageType: z
    .enum(["text", "image", "audio", "video", "file"])
    .optional()
    .default("text"),
  mediaUrls: z
    .array(
      z
        .string()
        .trim()
        .refine((u) => isSafeHttpUrl(u, { allowRelative: true }), {
          message: "Noto‘g‘ri media havolasi",
        })
    )
    .max(6, "Ko‘pi bilan 6 tagacha media biriktirish mumkin")
    .optional()
    .default([]),
});

/**
 * GET /api/messages/conversations/[id]/messages?cursor=[isoDate]&limit=30
 */
export async function GET(req: NextRequest, context: RouteContext) {
  try {
    const authUser = await requireAuth(req);
    const { id: conversationId } = await context.params;
    if (!isValidUuid(conversationId)) {
      throw AppError.badRequest("Suhbat ID si noto‘g‘ri");
    }

    const { searchParams } = new URL(req.url);
    const cursor = searchParams.get("cursor") || undefined;
    const rawLimit = parseInt(searchParams.get("limit") || "30", 10);
    const limit = Math.min(Math.max(Number.isFinite(rawLimit) ? rawLimit : 30, 5), 100);

    const result = await MessagesService.getConversationMessages(
      authUser.userId,
      conversationId,
      cursor,
      limit
    );

    return successResponse(result);
  } catch (err) {
    return errorResponse(err);
  }
}

/**
 * POST /api/messages/conversations/[id]/messages
 * Send message in conversation
 */
export async function POST(req: NextRequest, context: RouteContext) {
  try {
    const authUser = await requireAuth(req);
    enforceRateLimit(`dm_send:${authUser.userId}`, 60, 60);

    const { id: conversationId } = await context.params;
    if (!isValidUuid(conversationId)) {
      throw AppError.badRequest("Suhbat ID si noto‘g‘ri");
    }

    const body = await req.json().catch(() => ({}));
    const parsed = SendMessageSchema.safeParse(body);
    if (!parsed.success) {
      throw AppError.validation(
        parsed.error.issues[0]?.message || "Xabar ma’lumotlari noto‘g‘ri"
      );
    }

    const { content, clientMessageId, replyToId, messageType, mediaUrls } = parsed.data;
    if (!content.trim() && mediaUrls.length === 0) {
      throw AppError.badRequest("Xabar matni talab qilinadi");
    }

    const message = await MessagesService.sendMessage(authUser.userId, {
      conversationId,
      content,
      clientMessageId,
      replyToId: replyToId || undefined,
      messageType,
      mediaUrls,
    });

    return successResponse({ message }, undefined, 201);
  } catch (err) {
    return errorResponse(err);
  }
}
