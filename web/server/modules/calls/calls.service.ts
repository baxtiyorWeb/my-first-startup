import { randomUUID } from "crypto";
import { and, desc, eq, inArray, or, sql } from "drizzle-orm";
import { AccessToken, RoomServiceClient, TrackSource } from "livekit-server-sdk";
import { db } from "@/server/db";
import {
  calls,
  conversationParticipants,
  conversations,
  follows,
  userBlocks,
  users,
} from "@/server/db/schema";
import { AppError } from "@/server/common/errors";
import { isValidUuid } from "@/server/common/security";
import { logger } from "@/server/common/logger";
import { ChatSettingsService } from "@/server/modules/messages/chat-settings.service";
import { realtimeHub } from "@/server/modules/messages/realtime-hub";
import { sendFcmPush } from "@/server/modules/notifications/fcm.service";

export type CallType = "audio" | "video";
export type CallStatus =
  | "ringing"
  | "active"
  | "ended"
  | "rejected"
  | "cancelled"
  | "missed"
  | "failed";

const RING_TIMEOUT_SECONDS = 45;
export const MAX_CALL_DURATION_SECONDS = 60;

const callLimitTimersKey = "__getersCallLimitTimers";
const callLimitTimers: Map<string, NodeJS.Timeout> =
  ((globalThis as Record<string, unknown>)[callLimitTimersKey] as
    | Map<string, NodeJS.Timeout>
    | undefined) ?? new Map();
(globalThis as Record<string, unknown>)[callLimitTimersKey] = callLimitTimers;

interface LiveKitConfig {
  url: string;
  httpUrl: string;
  apiKey: string;
  apiSecret: string;
}

export interface CallPeerDTO {
  id: string;
  name: string;
  handle: string;
  avatarUrl: string | null;
  verified: boolean;
}

export interface CallDTO {
  id: string;
  conversationId: string;
  type: CallType;
  status: CallStatus;
  role: "caller" | "callee";
  peer: CallPeerDTO;
  startedAt: string;
  answeredAt: string | null;
  endedAt: string | null;
  durationSeconds: number;
  maxDurationSeconds: number;
  expiresAt: string;
  endedReason: string | null;
}

export interface CallSessionDTO {
  call: CallDTO;
  livekitUrl: string;
  token: string;
}

type CallRow = typeof calls.$inferSelect;
type PeerRow = Pick<
  typeof users.$inferSelect,
  "id" | "name" | "handle" | "avatarUrl" | "verified"
>;

function resolveLiveKitConfig(): LiveKitConfig | null {
  const url = process.env.LIVEKIT_URL?.trim().replace(/\/+$/, "");
  const apiKey = process.env.LIVEKIT_API_KEY?.trim();
  const apiSecret = process.env.LIVEKIT_API_SECRET?.trim();
  if (!url || !apiKey || !apiSecret) return null;
  if (!url.startsWith("wss://") && !url.startsWith("ws://")) return null;
  return {
    url,
    httpUrl: url.replace(/^ws/, "http"),
    apiKey,
    apiSecret,
  };
}

function requireLiveKitConfig(): LiveKitConfig {
  const config = resolveLiveKitConfig();
  if (!config) {
    throw new AppError(
      "INTERNAL_ERROR",
      "Qo‘ng‘iroq xizmati hozircha sozlanmagan. Keyinroq urinib ko‘ring.",
      503
    );
  }
  return config;
}

export class CallsService {
  private static clearDurationLimit(callId: string): void {
    const existing = callLimitTimers.get(callId);
    if (existing) {
      clearTimeout(existing);
      callLimitTimers.delete(callId);
    }
  }

  private static scheduleDurationLimit(
    callId: string,
    roomName: string,
    delayMs: number
  ): void {
    this.clearDurationLimit(callId);
    const timer = setTimeout(async () => {
      callLimitTimers.delete(callId);
      try {
        const [ended] = await db
          .update(calls)
          .set({
            status: "ended",
            endedAt: sql`now()`,
            endedReason: "duration_limit",
            updatedAt: sql`now()`,
          })
          .where(and(eq(calls.id, callId), eq(calls.status, "active")))
          .returning();
        if (!ended) return;

        const participantRows = await this.loadParticipants(ended);
        realtimeHub.emitToUser(ended.callerId, {
          type: "call:update",
          data: { call: this.toDTO(ended, ended.callerId, participantRows) },
        });
        realtimeHub.emitToUser(ended.calleeId, {
          type: "call:update",
          data: { call: this.toDTO(ended, ended.calleeId, participantRows) },
        });

        const config = resolveLiveKitConfig();
        if (config) {
          void this.deleteRoom(config, roomName);
        }
      } catch (error) {
        logger.warn("CALL_LIMIT_TIMER_ERROR", "Failed closing timed call", {
          callId,
          error,
        });
      }
    }, Math.max(1000, delayMs));
    callLimitTimers.set(callId, timer);
  }

  /**
   * Lazily closes expired ringing invitations and active calls that hit the
   * mandatory 60-second backend limit.
   */
  private static async expireStaleCalls(): Promise<void> {
    await db
      .update(calls)
      .set({
        status: "missed",
        endedAt: sql`now()`,
        endedReason: "expired",
        updatedAt: sql`now()`,
      })
      .where(and(eq(calls.status, "ringing"), sql`${calls.expiresAt} < now()`));

    const overLimit = await db
      .update(calls)
      .set({
        status: "ended",
        endedAt: sql`now()`,
        endedReason: "duration_limit",
        updatedAt: sql`now()`,
      })
      .where(and(eq(calls.status, "active"), sql`${calls.expiresAt} <= now()`))
      .returning();

    if (overLimit.length > 0) {
      const config = resolveLiveKitConfig();
      for (const ended of overLimit) {
        this.clearDurationLimit(ended.id);
        const participantRows = await this.loadParticipants(ended);
        realtimeHub.emitToUser(ended.callerId, {
          type: "call:update",
          data: { call: this.toDTO(ended, ended.callerId, participantRows) },
        });
        realtimeHub.emitToUser(ended.calleeId, {
          type: "call:update",
          data: { call: this.toDTO(ended, ended.calleeId, participantRows) },
        });
        if (config) {
          void this.deleteRoom(config, ended.roomName);
        }
      }
    }
  }

  private static async loadParticipants(call: CallRow): Promise<PeerRow[]> {
    return db
      .select({
        id: users.id,
        name: users.name,
        handle: users.handle,
        avatarUrl: users.avatarUrl,
        verified: users.verified,
      })
      .from(users)
      .where(inArray(users.id, [call.callerId, call.calleeId]));
  }

  private static toDTO(
    call: CallRow,
    viewerId: string,
    participants: PeerRow[]
  ): CallDTO {
    const peerId = call.callerId === viewerId ? call.calleeId : call.callerId;
    const peer = participants.find((p) => p.id === peerId);
    const endMs = call.endedAt ? call.endedAt.getTime() : Date.now();
    const rawDuration = call.answeredAt
      ? Math.max(0, Math.round((endMs - call.answeredAt.getTime()) / 1000))
      : 0;
    const durationSeconds = Math.min(MAX_CALL_DURATION_SECONDS, rawDuration);

    return {
      id: call.id,
      conversationId: call.conversationId,
      type: call.callType as CallType,
      status: call.status as CallStatus,
      role: call.callerId === viewerId ? "caller" : "callee",
      peer: {
        id: peerId,
        name: peer?.name || "Geters foydalanuvchisi",
        handle: peer?.handle || "",
        avatarUrl: peer?.avatarUrl ?? null,
        verified: Boolean(peer?.verified),
      },
      startedAt: call.startedAt.toISOString(),
      answeredAt: call.answeredAt?.toISOString() ?? null,
      endedAt: call.endedAt?.toISOString() ?? null,
      durationSeconds,
      maxDurationSeconds: MAX_CALL_DURATION_SECONDS,
      expiresAt: call.expiresAt.toISOString(),
      endedReason: call.endedReason ?? null,
    };
  }

  private static async buildDTO(
    call: CallRow,
    viewerId: string
  ): Promise<CallDTO> {
    const participants = await this.loadParticipants(call);
    return this.toDTO(call, viewerId, participants);
  }

  private static async requireLiveCall(
    callId: string
  ): Promise<CallRow> {
    if (!isValidUuid(callId)) {
      throw AppError.notFound("Qo‘ng‘iroq topilmadi");
    }
    const [call] = await db
      .select()
      .from(calls)
      .where(eq(calls.id, callId))
      .limit(1);
    if (!call) throw AppError.notFound("Qo‘ng‘iroq topilmadi");
    return call;
  }

  private static ensureParticipant(call: CallRow, userId: string): void {
    if (call.callerId !== userId && call.calleeId !== userId) {
      // 404 (not 403) avoids leaking another user's call identifiers.
      throw AppError.notFound("Qo‘ng‘iroq topilmadi");
    }
  }

  private static async issueToken(
    config: LiveKitConfig,
    call: CallRow,
    user: PeerRow,
    ttlSeconds: number = MAX_CALL_DURATION_SECONDS + 5
  ): Promise<string> {
    const accessToken = new AccessToken(config.apiKey, config.apiSecret, {
      identity: user.id,
      name: user.name,
      ttl: Math.max(5, Math.floor(ttlSeconds)),
      metadata: JSON.stringify({ callId: call.id }),
    });

    accessToken.addGrant({
      roomJoin: true,
      room: call.roomName,
      canPublish: true,
      canSubscribe: true,
      canPublishData: false,
      canUpdateOwnMetadata: false,
      canPublishSources:
        call.callType === "video"
          ? [TrackSource.MICROPHONE, TrackSource.CAMERA]
          : [TrackSource.MICROPHONE],
    });

    return accessToken.toJwt();
  }

  private static async ensureRoom(
    config: LiveKitConfig,
    call: CallRow
  ): Promise<void> {
    try {
      const roomService = new RoomServiceClient(
        config.httpUrl,
        config.apiKey,
        config.apiSecret
      );
      await roomService.createRoom({
        name: call.roomName,
        emptyTimeout: Math.max(RING_TIMEOUT_SECONDS + 15, 60),
        departureTimeout: 20,
        maxParticipants: 2,
      });
    } catch (error) {
      // LiveKit auto-creates rooms on join; a control-plane hiccup must not
      // block a legitimate call invitation.
      logger.warn("CALL_ROOM_CREATE_FAILED", "LiveKit room pre-create failed", {
        callId: call.id,
        error,
      });
    }
  }

  private static async deleteRoom(
    config: LiveKitConfig,
    roomName: string
  ): Promise<void> {
    try {
      const roomService = new RoomServiceClient(
        config.httpUrl,
        config.apiKey,
        config.apiSecret
      );
      await roomService.deleteRoom(roomName);
    } catch {
      // Room may already be gone or empty; never fail a user action for this.
    }
  }

  static isEnabled(): boolean {
    return process.env.NEXT_PUBLIC_CALLS_ENABLED === "true";
  }

  static async startCall(
    userId: string,
    input: { conversationId?: string; type?: string }
  ): Promise<CallSessionDTO> {
    if (!this.isEnabled()) {
      throw AppError.forbidden("Audio va video qo‘ng‘iroqlar hozircha vaqtincha o‘chirilgan");
    }
    const config = requireLiveKitConfig();
    const conversationId = input.conversationId?.trim();
    const type = input.type?.trim();

    if (!conversationId || !isValidUuid(conversationId)) {
      throw AppError.badRequest("conversationId talab qilinadi");
    }
    if (type !== "audio" && type !== "video") {
      throw AppError.badRequest("Qo‘ng‘iroq turi audio yoki video bo‘lishi kerak");
    }

    const [conversation] = await db
      .select()
      .from(conversations)
      .where(eq(conversations.id, conversationId))
      .limit(1);
    if (!conversation || conversation.type !== "direct") {
      throw AppError.notFound("Suhbat topilmadi");
    }

    const participants = await db
      .select({ userId: conversationParticipants.userId })
      .from(conversationParticipants)
      .where(eq(conversationParticipants.conversationId, conversationId));

    if (!participants.some((p) => p.userId === userId)) {
      throw AppError.notFound("Suhbat topilmadi");
    }
    const calleeId = participants.find((p) => p.userId !== userId)?.userId;
    if (!calleeId) {
      throw AppError.conflict("Suhbat suhbatdoshisiz qo‘ng‘iroq qilib bo‘lmaydi");
    }

    await this.expireStaleCalls();

    const blocked = await db
      .select({ blockerId: userBlocks.blockerId })
      .from(userBlocks)
      .where(
        or(
          and(
            eq(userBlocks.blockerId, userId),
            eq(userBlocks.blockedId, calleeId)
          ),
          and(
            eq(userBlocks.blockerId, calleeId),
            eq(userBlocks.blockedId, userId)
          )
        )
      )
      .limit(1);
    if (blocked.length > 0) {
      throw AppError.forbidden("Bu foydalanuvchi bilan qo‘ng‘iroq mumkin emas");
    }

    const calleeChatSettings = await ChatSettingsService.getSettings(calleeId);
    if (calleeChatSettings.callsPermission === "nobody") {
      throw AppError.forbidden("Foydalanuvchi qo‘ng‘iroqlarni qabul qilmaydi");
    }
    if (calleeChatSettings.callsPermission === "followed") {
      const [followRow] = await db
        .select({ followerId: follows.followerId })
        .from(follows)
        .where(
          and(
            eq(follows.followerId, calleeId),
            eq(follows.followingId, userId)
          )
        )
        .limit(1);
      if (!followRow) {
        throw AppError.forbidden(
          "Foydalanuvchi faqat obunalaridan qo‘ng‘iroq qabul qiladi"
        );
      }
    }

    let call: CallRow | undefined;
    try {
      call = await db.transaction(async (tx) => {
        // Serialize concurrent call creation for both users so two devices can
        // never create overlapping live sessions.
        for (const id of [userId, calleeId].sort()) {
          await tx.execute(
            sql`select pg_advisory_xact_lock(hashtext(${id})::bigint)`
          );
        }

        const live = await tx
          .select({ id: calls.id })
          .from(calls)
          .where(
            and(
              inArray(calls.status, ["ringing", "active"]),
              or(
                eq(calls.callerId, userId),
                eq(calls.calleeId, userId),
                eq(calls.callerId, calleeId),
                eq(calls.calleeId, calleeId)
              )
            )
          )
          .limit(1);

        if (live.length > 0) {
          throw AppError.conflict("Allaqachon faol qo‘ng‘iroq mavjud");
        }

        const [inserted] = await tx
          .insert(calls)
          .values({
            conversationId,
            callerId: userId,
            calleeId,
            callType: type,
            status: "ringing",
            roomName: `call_${randomUUID()}`,
            expiresAt: sql`now() + interval '${sql.raw(String(RING_TIMEOUT_SECONDS))} seconds'`,
          })
          .returning();

        return inserted;
      });
    } catch (error) {
      if (error instanceof AppError) throw error;
      const code = (error as { code?: string })?.code;
      if (code === "23505") {
        throw AppError.conflict("Allaqachon faol qo‘ng‘iroq mavjud");
      }
      throw error;
    }

    if (!call) throw AppError.internal("Qo‘ng‘iroq yaratilmadi");

    await this.ensureRoom(config, call);

    const participantRows = await this.loadParticipants(call);
    const caller = this.toDTO(call, userId, participantRows);
    const callee = this.toDTO(call, calleeId, participantRows);
    const callerRow = participantRows.find((p) => p.id === userId);

    const token = await this.issueToken(
      config,
      call,
      {
        id: userId,
        name: callerRow?.name || "Geters foydalanuvchisi",
        handle: callerRow?.handle || "",
        avatarUrl: callerRow?.avatarUrl ?? null,
        verified: Boolean(callerRow?.verified),
      },
      RING_TIMEOUT_SECONDS + MAX_CALL_DURATION_SECONDS + 10
    );

    // Realtime signal for connected recipients (push covers background devices).
    realtimeHub.emitToUser(calleeId, {
      type: "call:update",
      data: { call: callee },
    });
    realtimeHub.emitToUser(userId, {
      type: "call:update",
      data: { call: caller },
    });

    const callerLabel = callerRow?.name || "Geters foydalanuvchisi";
    void sendFcmPush([calleeId], {
      title: type === "video" ? "Video qo‘ng‘iroq" : "Audio qo‘ng‘iroq",
      body: `${callerLabel} qo‘ng‘iroq qilmoqda`,
      link: `geters://call/${call.id}`,
      type: "call",
      targetId: call.id,
      data: {
        event: "incoming_call",
        callId: call.id,
        callType: type,
      },
    }).catch(() => null);

    return {
      call: caller,
      livekitUrl: config.url,
      token,
    };
  }

  static async getActiveCall(userId: string): Promise<CallDTO | null> {
    if (!this.isEnabled()) return null;
    await this.expireStaleCalls();
    const [call] = await db
      .select()
      .from(calls)
      .where(
        and(
          inArray(calls.status, ["ringing", "active"]),
          or(eq(calls.callerId, userId), eq(calls.calleeId, userId))
        )
      )
      .orderBy(desc(calls.startedAt))
      .limit(1);

    if (!call) return null;
    return this.buildDTO(call, userId);
  }

  static async getCall(userId: string, callId: string): Promise<CallDTO> {
    await this.expireStaleCalls();
    const call = await this.requireLiveCall(callId);
    this.ensureParticipant(call, userId);
    return this.buildDTO(call, userId);
  }

  static async getToken(
    userId: string,
    callId: string
  ): Promise<{ call: CallDTO; livekitUrl: string; token: string }> {
    const config = requireLiveKitConfig();
    await this.expireStaleCalls();
    const call = await this.requireLiveCall(callId);
    this.ensureParticipant(call, userId);

    if (call.status !== "ringing" && call.status !== "active") {
      throw AppError.conflict("Qo‘ng‘iroq yakunlangan");
    }
    if (call.calleeId === userId && call.status === "ringing") {
      throw AppError.conflict("Avval qo‘ng‘iroqni qabul qiling");
    }

    let tokenTtl = MAX_CALL_DURATION_SECONDS + 5;
    if (call.status === "active") {
      const remainingSec = Math.ceil(
        (call.expiresAt.getTime() - Date.now()) / 1000
      );
      if (remainingSec <= 0) {
        await this.finish(userId, call.id, "ended", "duration_limit");
        throw AppError.conflict("Qo‘ng‘iroq vaqti (1 daqiqa) tugadi");
      }
      tokenTtl = Math.max(5, Math.min(MAX_CALL_DURATION_SECONDS + 3, remainingSec + 3));
    } else {
      tokenTtl = RING_TIMEOUT_SECONDS + MAX_CALL_DURATION_SECONDS + 10;
    }

    const [participant] = await db
      .select({
        id: users.id,
        name: users.name,
        handle: users.handle,
        avatarUrl: users.avatarUrl,
        verified: users.verified,
      })
      .from(users)
      .where(eq(users.id, userId))
      .limit(1);

    if (!participant) throw AppError.notFound("Foydalanuvchi topilmadi");

    const token = await this.issueToken(config, call, participant, tokenTtl);
    return {
      call: await this.buildDTO(call, userId),
      livekitUrl: config.url,
      token,
    };
  }

  static async acceptCall(
    userId: string,
    callId: string
  ): Promise<CallSessionDTO> {
    const config = requireLiveKitConfig();
    await this.expireStaleCalls();
    const call = await this.requireLiveCall(callId);
    this.ensureParticipant(call, userId);
    if (call.calleeId !== userId) {
      throw AppError.forbidden("Faqat qabul qiluvchi qo‘ng‘iroqni qabul qilishi mumkin");
    }

    const [updated] = await db
      .update(calls)
      .set({
        status: "active",
        answeredAt: sql`now()`,
        expiresAt: sql`now() + interval '${sql.raw(String(MAX_CALL_DURATION_SECONDS))} seconds'`,
        updatedAt: sql`now()`,
      })
      .where(
        and(
          eq(calls.id, callId),
          eq(calls.calleeId, userId),
          eq(calls.status, "ringing"),
          sql`${calls.expiresAt} > now()`
        )
      )
      .returning();

    if (!updated) {
      throw AppError.conflict("Qo‘ng‘iroq allaqachon yakunlangan yoki javob berilgan");
    }

    this.scheduleDurationLimit(
      updated.id,
      updated.roomName,
      MAX_CALL_DURATION_SECONDS * 1000
    );

    const [calleeParticipant] = await db
      .select({
        id: users.id,
        name: users.name,
        handle: users.handle,
        avatarUrl: users.avatarUrl,
        verified: users.verified,
      })
      .from(users)
      .where(eq(users.id, userId))
      .limit(1);

    const token = await this.issueToken(
      config,
      updated,
      calleeParticipant ?? {
        id: userId,
        name: "Geters foydalanuvchisi",
        handle: "",
        avatarUrl: null,
        verified: false,
      }
    );
    const dto = await this.buildDTO(updated, userId);
    const callerDto = this.toDTO(
      updated,
      updated.callerId,
      await this.loadParticipants(updated)
    );

    realtimeHub.emitToUser(updated.callerId, {
      type: "call:update",
      data: { call: callerDto },
    });
    realtimeHub.emitToUser(updated.calleeId, {
      type: "call:update",
      data: { call: dto },
    });

    return { call: dto, livekitUrl: config.url, token };
  }

  private static async finish(
    userId: string,
    callId: string,
    status: CallStatus,
    reason: string
  ): Promise<CallDTO> {
    this.clearDurationLimit(callId);
    await this.expireStaleCalls();
    const call = await this.requireLiveCall(callId);
    this.ensureParticipant(call, userId);

    const [updated] = await db
      .update(calls)
      .set({
        status,
        endedAt: sql`now()`,
        endedReason: reason,
        updatedAt: sql`now()`,
      })
      .where(
        and(
          eq(calls.id, callId),
          inArray(calls.status, ["ringing", "active"])
        )
      )
      .returning();

    const finalCall = updated ?? call;
    const participantRows = await this.loadParticipants(finalCall);
    const dto = this.toDTO(finalCall, userId, participantRows);

    const callerDto = this.toDTO(finalCall, finalCall.callerId, participantRows);
    const calleeDto = this.toDTO(finalCall, finalCall.calleeId, participantRows);
    realtimeHub.emitToUser(finalCall.callerId, {
      type: "call:update",
      data: { call: callerDto },
    });
    realtimeHub.emitToUser(finalCall.calleeId, {
      type: "call:update",
      data: { call: calleeDto },
    });

    const config = resolveLiveKitConfig();
    if (config) {
      void this.deleteRoom(config, finalCall.roomName);
    }
    return dto;
  }

  static async rejectCall(userId: string, callId: string): Promise<CallDTO> {
    const call = await this.requireLiveCall(callId);
    this.ensureParticipant(call, userId);
    if (call.calleeId !== userId) {
      throw AppError.forbidden("Faqat qabul qiluvchi rad etishi mumkin");
    }
    return this.finish(userId, callId, "rejected", "rejected");
  }

  static async cancelCall(userId: string, callId: string): Promise<CallDTO> {
    const call = await this.requireLiveCall(callId);
    this.ensureParticipant(call, userId);
    if (call.callerId !== userId) {
      throw AppError.forbidden("Faqat qo‘ng‘iroq qiluvchi bekor qilishi mumkin");
    }
    return this.finish(userId, callId, "cancelled", "cancelled");
  }

  static async endCall(userId: string, callId: string): Promise<CallDTO> {
    const call = await this.requireLiveCall(callId);
    this.ensureParticipant(call, userId);

    if (call.status === "ringing") {
      return call.callerId === userId
        ? this.finish(userId, callId, "cancelled", "cancelled")
        : this.finish(userId, callId, "rejected", "rejected");
    }
    return this.finish(userId, callId, "ended", "ended");
  }

  static async getHistory(
    userId: string,
    options: { limit?: number; cursor?: string }
  ): Promise<{ calls: CallDTO[]; nextCursor: string | null }> {
    await this.expireStaleCalls();
    const limit = Math.min(Math.max(options.limit ?? 20, 1), 50);
    const cursorDate = options.cursor ? new Date(options.cursor) : null;
    const cursorValid =
      cursorDate instanceof Date && !Number.isNaN(cursorDate.getTime());

    const rows = await db
      .select()
      .from(calls)
      .where(
        and(
          or(eq(calls.callerId, userId), eq(calls.calleeId, userId)),
          inArray(calls.status, [
            "ended",
            "rejected",
            "cancelled",
            "missed",
            "failed",
          ]),
          cursorValid
            ? sql`${calls.createdAt} < ${cursorDate.toISOString()}`
            : undefined
        )
      )
      .orderBy(desc(calls.createdAt))
      .limit(limit + 1);

    const hasMore = rows.length > limit;
    const page = hasMore ? rows.slice(0, limit) : rows;
    const dtoList = await Promise.all(
      page.map((row) => this.buildDTO(row, userId))
    );

    return {
      calls: dtoList,
      nextCursor: hasMore
        ? page[page.length - 1]?.createdAt.toISOString() ?? null
        : null,
    };
  }
}
