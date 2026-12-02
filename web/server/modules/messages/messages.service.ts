import { eq, ne, and, or, desc, lt, gt, sql, inArray } from "drizzle-orm";
import { db } from "@/server/db";
import {
  conversations,
  conversationParticipants,
  messages,
  users,
  userBlocks,
  follows,
  messageReactions,
} from "@/server/db/schema";
import { AppError } from "@/server/common/errors";
import { realtimeHub } from "./realtime-hub";
import { ChatSettingsService } from "./chat-settings.service";
import { triggerNotification } from "@/server/modules/notifications/notifications.service";

export interface ReactionSummary {
  emoji: string;
  count: number;
  mine: boolean;
}

export interface ReplyPreview {
  id: string;
  content: string;
  senderId: string;
  senderName: string | null;
  messageType: string;
  isDeleted: boolean;
}

export interface ForwardedFrom {
  id: string | null;
  name: string;
}

export type MessageKind = "text" | "image" | "audio" | "video" | "file" | "system";

export interface MessageDTO {
  id: string;
  conversationId: string;
  senderId: string;
  content: string;
  messageType: MessageKind;
  mediaUrls: string[];
  clientMessageId?: string | null;
  replyToId?: string | null;
  replyTo?: ReplyPreview | null;
  forwardedFrom?: ForwardedFrom | null;
  editedAt?: string | null;
  reactions?: ReactionSummary[];
  isPinned?: boolean;
  createdAt: string;
  updatedAt: string;
}

export const ALLOWED_MESSAGE_KINDS: MessageKind[] = [
  "text",
  "image",
  "audio",
  "video",
  "file",
];

export const ALLOWED_REACTION_EMOJIS = ["👍", "❤️", "😂", "😮", "😢", "🔥"];

const MEDIA_PREVIEWS: Record<string, string> = {
  image: "📷 Rasm",
  video: "🎥 Video",
  audio: "🎤 Ovozli xabar",
  file: "📎 Fayl",
};

export interface ConversationDTO {
  id: string;
  type: "direct" | "group";
  peerUser: {
    id: string;
    name: string;
    handle: string;
    role: string;
    avatarUrl?: string | null;
    verified: boolean;
    isOnline: boolean;
    lastSeenAt?: string | null;
  };
  lastMessage?: {
    id: string;
    content: string;
    senderId: string;
    createdAt: string;
    isFromMe: boolean;
  } | null;
  unreadCount: number;
  updatedAt: string;
}

export class MessagesService {
  /**
   * Helper to generate deterministic pair key for 1-to-1 DMs
   */
  private static getPairKey(userA: string, userB: string): string {
    return [userA, userB].sort().join(":");
  }

  /**
   * Get or create a 1-to-1 direct conversation with another user
   */
  public static async getOrCreateDirectConversation(
    currentUserId: string,
    targetIdentifier: string
  ): Promise<ConversationDTO> {
    // 1. Resolve target user by ID or by handle
    const isUuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(
      targetIdentifier
    );
    const cleanHandle = targetIdentifier.replace(/^@/, "");

    const [targetUser] = await db
      .select({
        id: users.id,
        name: users.name,
        handle: users.handle,
        role: users.role,
        avatarUrl: users.avatarUrl,
        verified: users.verified,
        dmPermission: users.dmPermission,
        showOnlineStatus: users.showOnlineStatus,
        isDeactivated: users.isDeactivated,
      })
      .from(users)
      .where(
        isUuid
          ? eq(users.id, targetIdentifier)
          : or(eq(users.handle, cleanHandle), eq(users.handle, `@${cleanHandle}`))
      )
      .limit(1);

    if (!targetUser || targetUser.isDeactivated) {
      throw AppError.notFound("Foydalanuvchi topilmadi");
    }

    if (targetUser.id === currentUserId) {
      throw AppError.badRequest("O'zingizga xabar yubora olmaysiz");
    }

    // 2. Check blocking (bidirectional)
    const [block] = await db
      .select()
      .from(userBlocks)
      .where(
        or(
          and(
            eq(userBlocks.blockerId, currentUserId),
            eq(userBlocks.blockedId, targetUser.id)
          ),
          and(
            eq(userBlocks.blockerId, targetUser.id),
            eq(userBlocks.blockedId, currentUserId)
          )
        )
      )
      .limit(1);

    if (block) {
      throw AppError.forbidden("Ushbu foydalanuvchi bilan xabar almashish imkoni yo'q");
    }

    const pairKey = this.getPairKey(currentUserId, targetUser.id);

    // 3. Check if conversation already exists
    const [existingConv] = await db
      .select()
      .from(conversations)
      .where(eq(conversations.directPairKey, pairKey))
      .limit(1);

    if (existingConv) {
      // Calculate unread count
      const [participant] = await db
        .select()
        .from(conversationParticipants)
        .where(
          and(
            eq(conversationParticipants.conversationId, existingConv.id),
            eq(conversationParticipants.userId, currentUserId)
          )
        )
        .limit(1);

      const unreadCount = await this.getUnreadCount(
        existingConv.id,
        currentUserId,
        participant?.lastReadAt
      );

      const isOnline = targetUser.showOnlineStatus
        ? realtimeHub.isUserOnline(targetUser.id)
        : false;
      const lastSeen = targetUser.showOnlineStatus
        ? realtimeHub.getLastSeen(targetUser.id)?.toISOString() || null
        : null;

      return {
        id: existingConv.id,
        type: "direct",
        peerUser: {
          id: targetUser.id,
          name: targetUser.name,
          handle: targetUser.handle,
          role: targetUser.role,
          avatarUrl: targetUser.avatarUrl,
          verified: targetUser.verified,
          isOnline,
          lastSeenAt: lastSeen,
        },
        lastMessage: existingConv.lastMessageText
          ? {
              id: existingConv.lastMessageId || "",
              content: existingConv.lastMessageText,
              senderId: existingConv.lastMessageSenderId || "",
              createdAt: existingConv.lastMessageAt.toISOString(),
              isFromMe: existingConv.lastMessageSenderId === currentUserId,
            }
          : null,
        unreadCount,
        updatedAt: existingConv.updatedAt.toISOString(),
      };
    }

    // 4. Verify DM permissions before initiating a NEW conversation
    if (targetUser.dmPermission === "nobody") {
      throw AppError.forbidden("Foydalanuvchi shaxsiy xabarlarni qabul qilmaydi");
    }

    if (targetUser.dmPermission === "followed") {
      // Check if targetUser follows currentUserId
      const [isFollowing] = await db
        .select()
        .from(follows)
        .where(
          and(
            eq(follows.followerId, targetUser.id),
            eq(follows.followingId, currentUserId)
          )
        )
        .limit(1);

      if (!isFollowing) {
        throw AppError.forbidden(
          "Foydalanuvchi faqat o'zi kuzatgan hisoblardan xabarlarni qabul qiladi"
        );
      }
    }

    // 5. Create new conversation in transaction
    const newConv = await db.transaction(async (tx) => {
      const [created] = await tx
        .insert(conversations)
        .values({
          type: "direct",
          directPairKey: pairKey,
        })
        .onConflictDoNothing()
        .returning();

      // If race condition occurred and another request created it simultaneously
      const conv =
        created ||
        (
          await tx
            .select()
            .from(conversations)
            .where(eq(conversations.directPairKey, pairKey))
            .limit(1)
        )[0];

      if (!conv) {
        throw AppError.internal("Suhbat yaratishda xatolik yuz berdi");
      }

      // Insert participants
      await tx
        .insert(conversationParticipants)
        .values([
          { conversationId: conv.id, userId: currentUserId },
          { conversationId: conv.id, userId: targetUser.id },
        ])
        .onConflictDoNothing();

      return conv;
    });

    const isOnline = targetUser.showOnlineStatus
      ? realtimeHub.isUserOnline(targetUser.id)
      : false;

    return {
      id: newConv.id,
      type: "direct",
      peerUser: {
        id: targetUser.id,
        name: targetUser.name,
        handle: targetUser.handle,
        role: targetUser.role,
        avatarUrl: targetUser.avatarUrl,
        verified: targetUser.verified,
        isOnline,
        lastSeenAt: null,
      },
      lastMessage: null,
      unreadCount: 0,
      updatedAt: newConv.updatedAt.toISOString(),
    };
  }

  /**
   * Get all active conversations for current user
   */
  public static async getUserConversations(currentUserId: string): Promise<ConversationDTO[]> {
    // 1. Fetch user's active conversation memberships (bounded)
    const userMemberships = await db
      .select({
        conversationId: conversationParticipants.conversationId,
        lastReadAt: conversationParticipants.lastReadAt,
        isMuted: conversationParticipants.isMuted,
        isArchived: conversationParticipants.isArchived,
      })
      .from(conversationParticipants)
      .where(
        and(
          eq(conversationParticipants.userId, currentUserId),
          eq(conversationParticipants.isArchived, false)
        )
      )
      .limit(100);

    if (userMemberships.length === 0) return [];

    const convIds = userMemberships.map((m) => m.conversationId);

    // 2. Fetch conversations, peers, and batched unread counts in parallel (eliminates N+1)
    const [convRows, peerParticipants, unreadRows] = await Promise.all([
      db
        .select()
        .from(conversations)
        .where(inArray(conversations.id, convIds))
        .orderBy(desc(conversations.lastMessageAt)),
      db
        .select({
          conversationId: conversationParticipants.conversationId,
          user: {
            id: users.id,
            name: users.name,
            handle: users.handle,
            role: users.role,
            avatarUrl: users.avatarUrl,
            verified: users.verified,
            showOnlineStatus: users.showOnlineStatus,
          },
        })
        .from(conversationParticipants)
        .innerJoin(users, eq(conversationParticipants.userId, users.id))
        .where(
          and(
            inArray(conversationParticipants.conversationId, convIds),
            ne(conversationParticipants.userId, currentUserId)
          )
        ),
      db
        .select({
          conversationId: messages.conversationId,
          unread: sql<number>`count(*)::int`,
        })
        .from(messages)
        .innerJoin(
          conversationParticipants,
          and(
            eq(conversationParticipants.conversationId, messages.conversationId),
            eq(conversationParticipants.userId, currentUserId)
          )
        )
        .where(
          and(
            inArray(messages.conversationId, convIds),
            ne(messages.senderId, currentUserId),
            sql`${messages.deletedAt} IS NULL`,
            sql`(${conversationParticipants.lastReadAt} IS NULL OR ${messages.createdAt} > ${conversationParticipants.lastReadAt})`
          )
        )
        .groupBy(messages.conversationId),
    ]);

    const peerMap = new Map<string, (typeof peerParticipants)[0]["user"]>();
    for (const p of peerParticipants) {
      peerMap.set(p.conversationId, p.user);
    }

    const unreadMap = new Map<string, number>();
    for (const u of unreadRows) {
      unreadMap.set(u.conversationId, Number(u.unread) || 0);
    }

    // 3. Build ConversationDTO list
    const result: ConversationDTO[] = [];

    for (const conv of convRows) {
      const peer = peerMap.get(conv.id);
      if (!peer) continue;

      const unreadCount = unreadMap.get(conv.id) ?? 0;

      const isOnline = peer.showOnlineStatus ? realtimeHub.isUserOnline(peer.id) : false;
      const lastSeen = peer.showOnlineStatus
        ? realtimeHub.getLastSeen(peer.id)?.toISOString() || null
        : null;

      result.push({
        id: conv.id,
        type: conv.type as "direct" | "group",
        peerUser: {
          id: peer.id,
          name: peer.name,
          handle: peer.handle,
          role: peer.role,
          avatarUrl: peer.avatarUrl,
          verified: peer.verified,
          isOnline,
          lastSeenAt: lastSeen,
        },
        lastMessage: conv.lastMessageText
          ? {
              id: conv.lastMessageId || "",
              content: conv.lastMessageText,
              senderId: conv.lastMessageSenderId || "",
              createdAt: conv.lastMessageAt.toISOString(),
              isFromMe: conv.lastMessageSenderId === currentUserId,
            }
          : null,
        unreadCount,
        updatedAt: conv.lastMessageAt.toISOString(),
      });
    }

    return result;
  }

  /**
   * Get paginated messages in a conversation
   */
  public static async getConversationMessages(
    currentUserId: string,
    conversationId: string,
    cursor?: string,
    limit: number = 30
  ): Promise<{
    messages: MessageDTO[];
    peerLastReadAt: string | null;
    peerLastReadMessageId: string | null;
    hasMore: boolean;
    nextCursor: string | null;
    pinnedMessage: MessageDTO | null;
    pinnedAt: string | null;
  }> {
    const safeLimit = Math.min(Math.max(limit, 1), 100);

    // 1. Fetch conversation participants (checks membership and peer read state in 1 query)
    const participants = await db
      .select({
        userId: conversationParticipants.userId,
        lastReadAt: conversationParticipants.lastReadAt,
        lastReadMessageId: conversationParticipants.lastReadMessageId,
      })
      .from(conversationParticipants)
      .where(eq(conversationParticipants.conversationId, conversationId));

    const membership = participants.find((p) => p.userId === currentUserId);
    if (!membership) {
      throw AppError.forbidden("Suhbatga kirish huquqingiz yo'q");
    }
    const peerMembership = participants.find((p) => p.userId !== currentUserId);

    // 2. Query messages backward from cursor
    const queryConditions = [
      eq(messages.conversationId, conversationId),
      sql`${messages.deletedAt} IS NULL`,
    ];

    if (cursor) {
      const parsedCursor = new Date(cursor);
      if (Number.isNaN(parsedCursor.getTime())) {
        throw AppError.badRequest("Noto'g'ri cursor parametri");
      }
      queryConditions.push(lt(messages.createdAt, parsedCursor));
    }

    const rows = await db
      .select()
      .from(messages)
      .where(and(...queryConditions))
      .orderBy(desc(messages.createdAt))
      .limit(safeLimit + 1);

    const hasMore = rows.length > safeLimit;
    const items = hasMore ? rows.slice(0, safeLimit) : rows;

    // Reverse to chronological order (oldest to newest)
    items.reverse();

    const messageIds = items.map((m) => m.id);

    const replyIds = [...new Set(items.map((m) => m.replyToId).filter(Boolean))] as string[];

    const [reactionRows, replyMap, convMeta, viewerSettings, peerSettings] =
      await Promise.all([
        messageIds.length
          ? db
              .select({
                messageId: messageReactions.messageId,
                userId: messageReactions.userId,
                emoji: messageReactions.emoji,
              })
              .from(messageReactions)
              .where(inArray(messageReactions.messageId, messageIds))
          : Promise.resolve([]),
        this.loadReplyPreviewMap(replyIds),
        db
          .select({
            pinnedMessageId: conversations.pinnedMessageId,
            pinnedAt: conversations.pinnedAt,
          })
          .from(conversations)
          .where(eq(conversations.id, conversationId))
          .limit(1),
        ChatSettingsService.getSettings(currentUserId),
        peerMembership
          ? ChatSettingsService.getSettings(peerMembership.userId)
          : Promise.resolve(null),
      ]);

    const reactionMap = new Map<string, Map<string, { count: number; mine: boolean }>>();
    for (const r of reactionRows) {
      let perMessage = reactionMap.get(r.messageId);
      if (!perMessage) {
        perMessage = new Map();
        reactionMap.set(r.messageId, perMessage);
      }
      const summary = perMessage.get(r.emoji) ?? { count: 0, mine: false };
      summary.count += 1;
      if (r.userId === currentUserId) summary.mine = true;
      perMessage.set(r.emoji, summary);
    }

    const reactionsFor = (messageId: string): ReactionSummary[] => {
      const perMessage = reactionMap.get(messageId);
      if (!perMessage) return [];
      return [...perMessage.entries()]
        .map(([emoji, value]) => ({ emoji, count: value.count, mine: value.mine }))
        .sort((a, b) => b.count - a.count || a.emoji.localeCompare(b.emoji));
    };

    const pinnedId = convMeta[0]?.pinnedMessageId ?? null;
    const serialize = (m: (typeof items)[number]): MessageDTO => ({
      id: m.id,
      conversationId: m.conversationId,
      senderId: m.senderId,
      content: m.content,
      messageType: m.messageType as MessageKind,
      mediaUrls: m.mediaUrls,
      clientMessageId: m.clientMessageId,
      replyToId: m.replyToId,
      replyTo: m.replyToId ? replyMap.get(m.replyToId) ?? null : null,
      forwardedFrom: this.serializeForwardedFrom(m),
      editedAt: m.editedAt?.toISOString() ?? null,
      reactions: reactionsFor(m.id),
      isPinned: Boolean(pinnedId && m.id === pinnedId),
      createdAt: m.createdAt.toISOString(),
      updatedAt: m.updatedAt.toISOString(),
    });

    let pinnedMessage: MessageDTO | null = null;
    if (pinnedId) {
      const inPage = items.find((m) => m.id === pinnedId);
      if (inPage) {
        pinnedMessage = serialize(inPage);
      } else {
        const [pinnedRow] = await db
          .select()
          .from(messages)
          .where(
            and(
              eq(messages.id, pinnedId),
              eq(messages.conversationId, conversationId),
              sql`${messages.deletedAt} IS NULL`
            )
          )
          .limit(1);
        if (pinnedRow) pinnedMessage = serialize(pinnedRow);
      }
    }

    const showReadState =
      viewerSettings.readReceipts && (peerSettings?.readReceipts ?? true);

    return {
      messages: items.map(serialize),
      peerLastReadAt: showReadState
        ? peerMembership?.lastReadAt?.toISOString() || null
        : null,
      peerLastReadMessageId: showReadState
        ? peerMembership?.lastReadMessageId || null
        : null,
      hasMore,
      nextCursor: hasMore && items.length > 0 ? items[0].createdAt.toISOString() : null,
      pinnedMessage,
      pinnedAt: convMeta[0]?.pinnedAt?.toISOString() ?? null,
    };
  }

  /**
   * Send a new message with idempotency, validation, and real-time delivery
   */
  public static async sendMessage(
    currentUserId: string,
    input: {
      conversationId: string;
      content: string;
      clientMessageId?: string;
      replyToId?: string;
      messageType?: MessageKind;
      mediaUrls?: string[];
    }
  ): Promise<MessageDTO> {
    const { conversationId, clientMessageId, replyToId, mediaUrls = [] } = input;
    const requestedKind = input.messageType ?? "text";
    const messageType: MessageKind = ALLOWED_MESSAGE_KINDS.includes(requestedKind)
      ? requestedKind
      : "text";
    const content = (input.content || "").trim();

    if (!content && mediaUrls.length === 0) {
      throw AppError.badRequest("Xabar bo'sh bo'lishi mumkin emas");
    }

    if (content.length > 4000) {
      throw AppError.badRequest("Xabar uzunligi 4000 belgidan oshmasligi kerak");
    }

    // Verify replyToId belongs to the exact same conversation (prevents cross-conv IDOR)
    // and capture its preview in the same query for immediate hydration on POST + SSE.
    let replyPreview: ReplyPreview | null = null;
    if (replyToId) {
      const [replyTarget] = await db
        .select({
          id: messages.id,
          content: messages.content,
          senderId: messages.senderId,
          messageType: messages.messageType,
          deletedAt: messages.deletedAt,
          senderName: users.name,
        })
        .from(messages)
        .leftJoin(users, eq(messages.senderId, users.id))
        .where(and(eq(messages.id, replyToId), eq(messages.conversationId, conversationId)))
        .limit(1);
      if (!replyTarget) {
        throw AppError.badRequest("Javob berilayotgan xabar ushbu suhbatda topilmadi");
      }
      replyPreview = {
        id: replyTarget.id,
        content: replyTarget.deletedAt ? "" : replyTarget.content.slice(0, 160),
        senderId: replyTarget.senderId,
        senderName: replyTarget.senderName ?? null,
        messageType: replyTarget.messageType,
        isDeleted: Boolean(replyTarget.deletedAt),
      };
    }

    // 1. Authorize: verify participation
    const participants = await db
      .select({
        userId: conversationParticipants.userId,
      })
      .from(conversationParticipants)
      .where(eq(conversationParticipants.conversationId, conversationId));

    const participantIds = participants.map((p) => p.userId);
    if (!participantIds.includes(currentUserId)) {
      throw AppError.forbidden("Suhbat a'zosi emassiz");
    }

    const peerIds = participantIds.filter((id) => id !== currentUserId);

    // 2. Check blocking status with peers
    if (peerIds.length > 0) {
      const [block] = await db
        .select()
        .from(userBlocks)
        .where(
          or(
            and(
              eq(userBlocks.blockerId, currentUserId),
              inArray(userBlocks.blockedId, peerIds)
            ),
            and(
              inArray(userBlocks.blockerId, peerIds),
              eq(userBlocks.blockedId, currentUserId)
            )
          )
        )
        .limit(1);

      if (block) {
        throw AppError.forbidden("Foydalanuvchi bloklangan, xabar yuborib bo'lmaydi");
      }
    }

    // 3. Idempotency Check: prevent duplicate messages from network retries
    if (clientMessageId) {
      const [existing] = await db
        .select()
        .from(messages)
        .where(
          and(
            eq(messages.conversationId, conversationId),
            eq(messages.senderId, currentUserId),
            eq(messages.clientMessageId, clientMessageId)
          )
        )
        .limit(1);

      if (existing) {
        const existingReplyPreview = existing.replyToId
          ? (replyPreview && existing.replyToId === replyPreview.id
              ? replyPreview
              : (await this.loadReplyPreviewMap([existing.replyToId])).get(existing.replyToId) ?? null)
          : null;
        return {
          id: existing.id,
          conversationId: existing.conversationId,
          senderId: existing.senderId,
          content: existing.content,
          messageType: existing.messageType as any,
          mediaUrls: existing.mediaUrls,
          clientMessageId: existing.clientMessageId,
          replyToId: existing.replyToId,
          replyTo: existingReplyPreview,
          forwardedFrom: this.serializeForwardedFrom(existing),
          createdAt: existing.createdAt.toISOString(),
          updatedAt: existing.updatedAt.toISOString(),
        };
      }
    }

    // 4. Persist in transaction
    const savedMessage = await db.transaction(async (tx) => {
      const [inserted] = await tx
        .insert(messages)
        .values({
          conversationId,
          senderId: currentUserId,
          content,
          messageType,
          mediaUrls,
          clientMessageId,
          replyToId: replyToId || null,
        })
        .returning();

      // Update conversation last message metadata
      await tx
        .update(conversations)
        .set({
          lastMessageId: inserted.id,
          lastMessageText: this.mediaPreview(messageType, content),
          lastMessageSenderId: currentUserId,
          lastMessageAt: inserted.createdAt,
          updatedAt: new Date(),
        })
        .where(eq(conversations.id, conversationId));

      // Update sender's read marker
      await tx
        .update(conversationParticipants)
        .set({
          lastReadMessageId: inserted.id,
          lastReadAt: inserted.createdAt,
        })
        .where(
          and(
            eq(conversationParticipants.conversationId, conversationId),
            eq(conversationParticipants.userId, currentUserId)
          )
        );

      return inserted;
    });

    const messageDTO: MessageDTO = {
      id: savedMessage.id,
      conversationId: savedMessage.conversationId,
      senderId: savedMessage.senderId,
      content: savedMessage.content,
      messageType: savedMessage.messageType as MessageKind,
      mediaUrls: savedMessage.mediaUrls,
      clientMessageId: savedMessage.clientMessageId,
      replyToId: savedMessage.replyToId,
      replyTo: replyPreview,
      forwardedFrom: this.serializeForwardedFrom(savedMessage),
      editedAt: null,
      reactions: [],
      isPinned: false,
      createdAt: savedMessage.createdAt.toISOString(),
      updatedAt: savedMessage.updatedAt.toISOString(),
    };

    // 5. Broadcast real-time event to all participants with sender info
    const [senderUser] = await db
      .select({
        id: users.id,
        name: users.name,
        handle: users.handle,
        avatarUrl: users.avatarUrl,
      })
      .from(users)
      .where(eq(users.id, currentUserId))
      .limit(1);

    realtimeHub.emitToUsers(participantIds, {
      type: "message:new",
      data: {
        conversationId,
        message: messageDTO,
        sender: senderUser || { id: currentUserId, name: "Foydalanuvchi", handle: "" },
      },
    });

    // 6. Push & In-App Notification for message recipients
    const notificationBody = content || MEDIA_PREVIEWS[messageType] || "Xabar yuborildi";
    const messagePreview =
      notificationBody.length > 80
        ? `${notificationBody.slice(0, 80)}...`
        : notificationBody;
    const senderTitle = senderUser?.name || "Yangi xabar";
    const chatLink = `/dashboard/messages?conv=${conversationId}`;

    for (const peerId of peerIds) {
      triggerNotification({
        recipientId: peerId,
        actorId: currentUserId,
        type: "message",
        targetId: conversationId,
        targetType: "user",
        title: senderTitle,
        message: messagePreview,
        link: chatLink,
      }).catch((err) => {
        console.warn("[MESSAGE NOTIFICATION WARN]:", err);
      });
    }

    return messageDTO;
  }

  /**
   * Mark a conversation as read by the current user (requires participant membership)
   */
  public static async markConversationAsRead(
    currentUserId: string,
    conversationId: string,
    lastMessageId?: string
  ): Promise<void> {
    const participants = await db
      .select({ userId: conversationParticipants.userId })
      .from(conversationParticipants)
      .where(eq(conversationParticipants.conversationId, conversationId));

    if (!participants.some((p) => p.userId === currentUserId)) {
      throw AppError.forbidden("Suhbat a'zosi emassiz");
    }

    const now = new Date();

    let resolvedLastMessageId = lastMessageId;
    if (!resolvedLastMessageId) {
      const [latest] = await db
        .select({ id: messages.id })
        .from(messages)
        .where(eq(messages.conversationId, conversationId))
        .orderBy(desc(messages.createdAt))
        .limit(1);
      resolvedLastMessageId = latest?.id;
    }

    await db
      .update(conversationParticipants)
      .set({
        lastReadMessageId: resolvedLastMessageId || null,
        lastReadAt: now,
      })
      .where(
        and(
          eq(conversationParticipants.conversationId, conversationId),
          eq(conversationParticipants.userId, currentUserId)
        )
      );

    const [settings, peerIds] = await Promise.all([
      ChatSettingsService.getSettings(currentUserId),
      Promise.resolve(
        participants.filter((p) => p.userId !== currentUserId).map((p) => p.userId)
      ),
    ]);

    if (!settings.readReceipts) return;

    realtimeHub.emitToUsers(peerIds, {
      type: "message:read",
      data: {
        conversationId,
        readerId: currentUserId,
        lastReadMessageId: resolvedLastMessageId || null,
        lastReadAt: now.toISOString(),
      },
    });
  }

  /**
   * Set typing state (requires participant membership)
   */
  public static async setTyping(
    currentUserId: string,
    conversationId: string,
    isTyping: boolean
  ): Promise<void> {
    const participants = await db
      .select({ userId: conversationParticipants.userId })
      .from(conversationParticipants)
      .where(eq(conversationParticipants.conversationId, conversationId));

    if (!participants.some((p) => p.userId === currentUserId)) {
      throw AppError.forbidden("Suhbat a'zosi emassiz");
    }

    if (isTyping) {
      const settings = await ChatSettingsService.getSettings(currentUserId);
      if (!settings.typingIndicators) return;
    }

    const peerIds = participants.filter((p) => p.userId !== currentUserId).map((p) => p.userId);
    realtimeHub.setTyping(conversationId, currentUserId, peerIds, isTyping);
  }

  /**
   * Sync missed messages since a specific timestamp across all user conversations (bounded)
   */
  public static async syncMissedMessages(
    currentUserId: string,
    sinceIsoDate: string
  ): Promise<MessageDTO[]> {
    const since = new Date(sinceIsoDate);
    if (isNaN(since.getTime())) return [];

    // Find all conversations of user
    const memberships = await db
      .select({ conversationId: conversationParticipants.conversationId })
      .from(conversationParticipants)
      .where(eq(conversationParticipants.userId, currentUserId))
      .limit(100);

    if (memberships.length === 0) return [];
    const convIds = memberships.map((m) => m.conversationId);

    const missed = await db
      .select()
      .from(messages)
      .where(
        and(
          inArray(messages.conversationId, convIds),
          gt(messages.createdAt, since),
          sql`${messages.deletedAt} IS NULL`
        )
      )
      .orderBy(messages.createdAt)
      .limit(200);

    const replyIds = [...new Set(missed.map((m) => m.replyToId).filter(Boolean))] as string[];
    const replyMap = await this.loadReplyPreviewMap(replyIds);

    return missed.map((m) => ({
      id: m.id,
      conversationId: m.conversationId,
      senderId: m.senderId,
      content: m.content,
      messageType: m.messageType as any,
      mediaUrls: m.mediaUrls,
      clientMessageId: m.clientMessageId,
      replyToId: m.replyToId,
      replyTo: m.replyToId ? replyMap.get(m.replyToId) ?? null : null,
      forwardedFrom: this.serializeForwardedFrom(m),
      createdAt: m.createdAt.toISOString(),
      updatedAt: m.updatedAt.toISOString(),
    }));
  }

  private static async loadReplyPreviewMap(
    replyIds: string[]
  ): Promise<Map<string, ReplyPreview>> {
    const replyMap = new Map<string, ReplyPreview>();
    if (replyIds.length === 0) return replyMap;
    const replyRows = await db
      .select({
        id: messages.id,
        content: messages.content,
        senderId: messages.senderId,
        messageType: messages.messageType,
        deletedAt: messages.deletedAt,
        senderName: users.name,
      })
      .from(messages)
      .leftJoin(users, eq(messages.senderId, users.id))
      .where(inArray(messages.id, replyIds));
    for (const r of replyRows) {
      replyMap.set(r.id, {
        id: r.id,
        content: r.deletedAt ? "" : r.content.slice(0, 160),
        senderId: r.senderId,
        senderName: r.senderName ?? null,
        messageType: r.messageType,
        isDeleted: Boolean(r.deletedAt),
      });
    }
    return replyMap;
  }

  // ------------------------------------------------------ message mutations

  /**
   * Ensures the caller belongs to the conversation and returns all member ids.
   * Every mutation below goes through this guard before touching a message.
   */
  private static async requireParticipant(
    userId: string,
    conversationId: string
  ): Promise<string[]> {
    const participants = await db
      .select({ userId: conversationParticipants.userId })
      .from(conversationParticipants)
      .where(eq(conversationParticipants.conversationId, conversationId));

    const ids = participants.map((p) => p.userId);
    if (!ids.includes(userId)) {
      throw AppError.forbidden("Suhbat a'zosi emassiz");
    }
    return ids;
  }

  /**
   * Loads a live (not deleted) message that belongs to the given conversation.
   */
  private static async findLiveMessage(
    messageId: string,
    conversationId: string
  ): Promise<typeof messages.$inferSelect | null> {
    const [row] = await db
      .select()
      .from(messages)
      .where(
        and(
          eq(messages.id, messageId),
          eq(messages.conversationId, conversationId),
          sql`${messages.deletedAt} IS NULL`
        )
      )
      .limit(1);
    return row ?? null;
  }

  private static serializeForwardedFrom(row: {
    forwardedFromId?: string | null;
    forwardedFromName?: string | null;
  }): ForwardedFrom | null {
    const name = row.forwardedFromName?.trim();
    if (!name) return null;
    return {
      id: row.forwardedFromId ?? null,
      name,
    };
  }

  private static toMessageDTO(
    row: typeof messages.$inferSelect,
    extra?: Partial<MessageDTO>
  ): MessageDTO {
    return {
      id: row.id,
      conversationId: row.conversationId,
      senderId: row.senderId,
      content: row.content,
      messageType: row.messageType as MessageKind,
      mediaUrls: row.mediaUrls,
      clientMessageId: row.clientMessageId,
      replyToId: row.replyToId,
      replyTo: null,
      forwardedFrom: this.serializeForwardedFrom(row),
      editedAt: row.editedAt?.toISOString() ?? null,
      reactions: [],
      isPinned: false,
      createdAt: row.createdAt.toISOString(),
      updatedAt: row.updatedAt.toISOString(),
      ...extra,
    };
  }

  private static mediaPreview(kind: MessageKind, content: string): string {
    if (content) return content.slice(0, 100);
    return MEDIA_PREVIEWS[kind] ?? "Xabar";
  }

  /**
   * Edit the text of an own message. Media-only messages may add a caption.
   */
  public static async editMessage(
    currentUserId: string,
    conversationId: string,
    messageId: string,
    rawContent: string
  ): Promise<MessageDTO> {
    await this.requireParticipant(currentUserId, conversationId);

    const content = (rawContent || "").trim();
    if (!content) {
      throw AppError.badRequest("Xabar matni bo'sh bo'lishi mumkin emas");
    }
    if (content.length > 4000) {
      throw AppError.badRequest("Xabar uzunligi 4000 belgidan oshmasligi kerak");
    }

    const message = await this.findLiveMessage(messageId, conversationId);
    if (!message) throw AppError.notFound("Xabar topilmadi");
    if (message.senderId !== currentUserId) {
      throw AppError.forbidden("Faqat o'z xabaringizni tahrirlashingiz mumkin");
    }

    const now = new Date();
    const [updated] = await db
      .update(messages)
      .set({ content, editedAt: now, updatedAt: now })
      .where(eq(messages.id, messageId))
      .returning();

    const [conversation] = await db
      .select({ lastMessageId: conversations.lastMessageId })
      .from(conversations)
      .where(eq(conversations.id, conversationId))
      .limit(1);

    if (conversation?.lastMessageId === messageId) {
      await db
        .update(conversations)
        .set({ lastMessageText: this.mediaPreview(updated.messageType as MessageKind, content) })
        .where(eq(conversations.id, conversationId));
    }

    const replyTo = updated.replyToId
      ? (await this.loadReplyPreviewMap([updated.replyToId])).get(updated.replyToId) ?? null
      : null;
    const dto = this.toMessageDTO(updated, { replyTo });
    const participantIds = await this.requireParticipant(currentUserId, conversationId);
    realtimeHub.emitToUsers(participantIds, {
      type: "message:updated",
      data: { conversationId, message: dto },
    });
    return dto;
  }

  /**
   * Soft-delete an own message and notify every participant.
   */
  public static async deleteMessage(
    currentUserId: string,
    conversationId: string,
    messageId: string
  ): Promise<{ messageId: string; deletedAt: string }> {
    await this.requireParticipant(currentUserId, conversationId);

    const message = await this.findLiveMessage(messageId, conversationId);
    if (!message) throw AppError.notFound("Xabar topilmadi");
    if (message.senderId !== currentUserId) {
      throw AppError.forbidden("Faqat o'z xabaringizni o'chirishingiz mumkin");
    }

    const now = new Date();
    await db
      .update(messages)
      .set({ deletedAt: now, content: "", mediaUrls: [], updatedAt: now })
      .where(eq(messages.id, messageId));

    const [conversation] = await db
      .select({ lastMessageId: conversations.lastMessageId })
      .from(conversations)
      .where(eq(conversations.id, conversationId))
      .limit(1);

    if (conversation?.lastMessageId === messageId) {
      await db
        .update(conversations)
        .set({ lastMessageText: "Xabar o'chirildi" })
        .where(eq(conversations.id, conversationId));
    }

    const participantIds = await this.requireParticipant(currentUserId, conversationId);
    realtimeHub.emitToUsers(participantIds, {
      type: "message:deleted",
      data: { conversationId, messageId, deletedAt: now.toISOString() },
    });

    return { messageId, deletedAt: now.toISOString() };
  }

  private static async aggregateReactions(
    messageId: string,
    currentUserId: string
  ): Promise<ReactionSummary[]> {
    const rows = await db
      .select({
        emoji: messageReactions.emoji,
        userId: messageReactions.userId,
      })
      .from(messageReactions)
      .where(eq(messageReactions.messageId, messageId));

    const grouped = new Map<string, { count: number; mine: boolean }>();
    for (const row of rows) {
      const entry = grouped.get(row.emoji) ?? { count: 0, mine: false };
      entry.count += 1;
      if (row.userId === currentUserId) entry.mine = true;
      grouped.set(row.emoji, entry);
    }

    return [...grouped.entries()]
      .map(([emoji, value]) => ({ emoji, count: value.count, mine: value.mine }))
      .sort((a, b) => b.count - a.count || a.emoji.localeCompare(b.emoji));
  }

  /**
   * Toggle a reaction. A user keeps at most one reaction per message.
   */
  public static async toggleReaction(
    currentUserId: string,
    conversationId: string,
    messageId: string,
    emoji: string
  ): Promise<ReactionSummary[]> {
    await this.requireParticipant(currentUserId, conversationId);

    if (!ALLOWED_REACTION_EMOJIS.includes(emoji)) {
      throw AppError.badRequest("Bu reaksiyaga ruxsat berilmagan");
    }

    const message = await this.findLiveMessage(messageId, conversationId);
    if (!message) throw AppError.notFound("Xabar topilmadi");

    const [existing] = await db
      .select()
      .from(messageReactions)
      .where(
        and(
          eq(messageReactions.messageId, messageId),
          eq(messageReactions.userId, currentUserId)
        )
      )
      .limit(1);

    if (existing && existing.emoji === emoji) {
      await db
        .delete(messageReactions)
        .where(
          and(
            eq(messageReactions.messageId, messageId),
            eq(messageReactions.userId, currentUserId)
          )
        );
    } else if (existing) {
      await db
        .update(messageReactions)
        .set({ emoji })
        .where(
          and(
            eq(messageReactions.messageId, messageId),
            eq(messageReactions.userId, currentUserId)
          )
        );
    } else {
      await db
        .insert(messageReactions)
        .values({ messageId, userId: currentUserId, emoji })
        .onConflictDoNothing();
    }

    const reactions = await this.aggregateReactions(messageId, currentUserId);
    const participantIds = await this.requireParticipant(currentUserId, conversationId);
    realtimeHub.emitToUsers(participantIds, {
      type: "message:reaction",
      data: {
        conversationId,
        messageId,
        reactions,
        userId: currentUserId,
        emoji,
      },
    });
    return reactions;
  }

  /**
   * Pin or unpin a message for everyone in the conversation.
   */
  public static async setPinnedMessage(
    currentUserId: string,
    conversationId: string,
    messageId: string | null
  ): Promise<{
    pinnedMessageId: string | null;
    pinnedAt: string | null;
    message: MessageDTO | null;
  }> {
    await this.requireParticipant(currentUserId, conversationId);

    let pinnedMessage: MessageDTO | null = null;
    if (messageId) {
      const message = await this.findLiveMessage(messageId, conversationId);
      if (!message) throw AppError.notFound("Xabar topilmadi");
      pinnedMessage = this.toMessageDTO(message, { isPinned: true });
    }

    const now = new Date();
    await db
      .update(conversations)
      .set({
        pinnedMessageId: messageId,
        pinnedAt: messageId ? now : null,
        pinnedBy: messageId ? currentUserId : null,
      })
      .where(eq(conversations.id, conversationId));

    const participantIds = await this.requireParticipant(currentUserId, conversationId);
    realtimeHub.emitToUsers(participantIds, {
      type: "message:pin",
      data: {
        conversationId,
        pinnedMessageId: messageId,
        pinnedAt: messageId ? now.toISOString() : null,
        pinnedBy: messageId ? currentUserId : null,
        message: pinnedMessage,
      },
    });

    return {
      pinnedMessageId: messageId,
      pinnedAt: messageId ? now.toISOString() : null,
      message: pinnedMessage,
    };
  }

  /**
   * Forward a message into one or more conversations the caller belongs to.
   */
  public static async forwardMessage(
    currentUserId: string,
    sourceConversationId: string,
    messageId: string,
    targetConversationIds: string[]
  ): Promise<{ forwarded: number; messages: MessageDTO[] }> {
    await this.requireParticipant(currentUserId, sourceConversationId);

    const message = await this.findLiveMessage(messageId, sourceConversationId);
    if (!message) throw AppError.notFound("Xabar topilmadi");

    const targets = [...new Set(targetConversationIds)]
      .filter((id) => id && id !== sourceConversationId)
      .slice(0, 5);

    if (targets.length === 0) {
      throw AppError.badRequest("Yo'naltirish uchun suhbat tanlanmagan");
    }

    const [senderUser] = await db
      .select({ id: users.id, name: users.name, handle: users.handle, avatarUrl: users.avatarUrl })
      .from(users)
      .where(eq(users.id, currentUserId))
      .limit(1);

    let forwardedFromId: string | null = message.forwardedFromId ?? null;
    let forwardedFromName: string | null = message.forwardedFromName ?? null;
    if (!forwardedFromName) {
      if (message.senderId === currentUserId && senderUser?.name) {
        forwardedFromId = senderUser.id;
        forwardedFromName = senderUser.name;
      } else {
        const [origAuthor] = await db
          .select({ id: users.id, name: users.name })
          .from(users)
          .where(eq(users.id, message.senderId))
          .limit(1);
        forwardedFromId = origAuthor?.id ?? message.senderId;
        forwardedFromName = origAuthor?.name || "Foydalanuvchi";
      }
    }

    const forwardedMessages: MessageDTO[] = [];

    for (const targetId of targets) {
      const participantIds = await this.requireParticipant(currentUserId, targetId);

      const saved = await db.transaction(async (tx) => {
        const [inserted] = await tx
          .insert(messages)
          .values({
            conversationId: targetId,
            senderId: currentUserId,
            content: message.content,
            messageType: message.messageType,
            mediaUrls: message.mediaUrls,
            replyToId: null,
            forwardedFromId,
            forwardedFromName,
          })
          .returning();

        await tx
          .update(conversations)
          .set({
            lastMessageId: inserted.id,
            lastMessageText: this.mediaPreview(
              inserted.messageType as MessageKind,
              inserted.content
            ),
            lastMessageSenderId: currentUserId,
            lastMessageAt: inserted.createdAt,
            updatedAt: new Date(),
          })
          .where(eq(conversations.id, targetId));

        await tx
          .update(conversationParticipants)
          .set({ lastReadMessageId: inserted.id, lastReadAt: inserted.createdAt })
          .where(
            and(
              eq(conversationParticipants.conversationId, targetId),
              eq(conversationParticipants.userId, currentUserId)
            )
          );

        return inserted;
      });

      const dto = this.toMessageDTO(saved);
      forwardedMessages.push(dto);

      realtimeHub.emitToUsers(participantIds, {
        type: "message:new",
        data: {
          conversationId: targetId,
          message: dto,
          sender: senderUser || { id: currentUserId, name: "Foydalanuvchi", handle: "" },
          forwarded: true,
        },
      });
    }

    return { forwarded: forwardedMessages.length, messages: forwardedMessages };
  }

  /**
   * Full-text (case-insensitive substring) search inside one conversation.
   */
  public static async searchMessages(
    currentUserId: string,
    conversationId: string,
    query: string,
    limit: number = 30
  ): Promise<MessageDTO[]> {
    await this.requireParticipant(currentUserId, conversationId);

    const clean = (query || "").trim();
    if (clean.length < 2) return [];

    const safeLimit = Math.min(Math.max(limit, 1), 50);
    const pattern = `%${clean.replace(/[\\%_]/g, "\\$&")}%`;

    const rows = await db
      .select()
      .from(messages)
      .where(
        and(
          eq(messages.conversationId, conversationId),
          sql`${messages.deletedAt} IS NULL`,
          sql`${messages.content} ILIKE ${pattern}`
        )
      )
      .orderBy(desc(messages.createdAt))
      .limit(safeLimit);

    return rows.map((row) => this.toMessageDTO(row));
  }

  /**
   * Get unread count helper
   */
  private static async getUnreadCount(
    conversationId: string,
    userId: string,
    lastReadAt?: Date | null
  ): Promise<number> {
    const conditions = [
      eq(messages.conversationId, conversationId),
      sql`${messages.senderId} != ${userId}`,
      sql`${messages.deletedAt} IS NULL`,
    ];

    if (lastReadAt) {
      conditions.push(gt(messages.createdAt, lastReadAt));
    }

    const [row] = await db
      .select({ count: sql<number>`count(*)::int` })
      .from(messages)
      .where(and(...conditions));

    return row?.count || 0;
  }
}
