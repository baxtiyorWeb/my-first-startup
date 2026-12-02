import { eq } from "drizzle-orm";
import { db } from "@/server/db";
import { chatSettings, users } from "@/server/db/schema";
import { AppError } from "@/server/common/errors";
import { invalidateAuthCache } from "@/server/common/server-cache";
import { realtimeHub } from "@/server/modules/messages/realtime-hub";

export type DmPermission = "everyone" | "followed" | "nobody";

export interface ChatSettingsDTO {
  dmPermission: DmPermission;
  callsPermission: DmPermission;
  readReceipts: boolean;
  typingIndicators: boolean;
  showOnlineStatus: boolean;
  soundEnabled: boolean;
  enterToSend: boolean;
}

const DEFAULT_CHAT_SETTINGS: ChatSettingsDTO = {
  dmPermission: "everyone",
  callsPermission: "everyone",
  readReceipts: true,
  typingIndicators: true,
  showOnlineStatus: true,
  soundEnabled: true,
  enterToSend: true,
};

const CACHE_TTL_MS = 30_000;
const globalKey = "__getersChatSettingsCache";
const cacheStore: Map<string, { value: ChatSettingsDTO; expiresAt: number }> =
  (globalThis as Record<string, unknown>)[globalKey] as
    | Map<string, { value: ChatSettingsDTO; expiresAt: number }>
    | undefined ?? new Map();
(globalThis as Record<string, unknown>)[globalKey] = cacheStore;

function normalizePermission(raw: string | null | undefined): DmPermission {
  if (raw === "followed" || raw === "nobody") return raw;
  return "everyone";
}

export class ChatSettingsService {
  static invalidate(userId: string): void {
    cacheStore.delete(userId);
  }

  static async getSettings(userId: string): Promise<ChatSettingsDTO> {
    const cached = cacheStore.get(userId);
    const now = Date.now();
    if (cached && cached.expiresAt > now) {
      return cached.value;
    }

    const [[userRow], [chatRow]] = await Promise.all([
      db
        .select({
          dmPermission: users.dmPermission,
          showOnlineStatus: users.showOnlineStatus,
        })
        .from(users)
        .where(eq(users.id, userId))
        .limit(1),
      db
        .select()
        .from(chatSettings)
        .where(eq(chatSettings.userId, userId))
        .limit(1),
    ]);

    if (!userRow) {
      throw AppError.notFound("Foydalanuvchi topilmadi");
    }

    const dto: ChatSettingsDTO = {
      dmPermission: normalizePermission(userRow.dmPermission),
      callsPermission: normalizePermission(chatRow?.callsPermission),
      readReceipts: chatRow?.readReceipts ?? DEFAULT_CHAT_SETTINGS.readReceipts,
      typingIndicators:
        chatRow?.typingIndicators ?? DEFAULT_CHAT_SETTINGS.typingIndicators,
      showOnlineStatus: userRow.showOnlineStatus ?? true,
      soundEnabled: chatRow?.soundEnabled ?? DEFAULT_CHAT_SETTINGS.soundEnabled,
      enterToSend: chatRow?.enterToSend ?? DEFAULT_CHAT_SETTINGS.enterToSend,
    };

    cacheStore.set(userId, { value: dto, expiresAt: now + CACHE_TTL_MS });
    return dto;
  }

  static async updateSettings(
    userId: string,
    patch: Partial<ChatSettingsDTO>
  ): Promise<ChatSettingsDTO> {
    const now = new Date();
    const userUpdates: Partial<typeof users.$inferInsert> = {};
    if (patch.dmPermission !== undefined) {
      userUpdates.dmPermission = normalizePermission(patch.dmPermission);
    }
    if (patch.showOnlineStatus !== undefined) {
      userUpdates.showOnlineStatus = Boolean(patch.showOnlineStatus);
    }

    const chatPatch: {
      callsPermission?: string;
      readReceipts?: boolean;
      typingIndicators?: boolean;
      soundEnabled?: boolean;
      enterToSend?: boolean;
    } = {};
    if (patch.callsPermission !== undefined) {
      chatPatch.callsPermission = normalizePermission(patch.callsPermission);
    }
    if (patch.readReceipts !== undefined) {
      chatPatch.readReceipts = Boolean(patch.readReceipts);
    }
    if (patch.typingIndicators !== undefined) {
      chatPatch.typingIndicators = Boolean(patch.typingIndicators);
    }
    if (patch.soundEnabled !== undefined) {
      chatPatch.soundEnabled = Boolean(patch.soundEnabled);
    }
    if (patch.enterToSend !== undefined) {
      chatPatch.enterToSend = Boolean(patch.enterToSend);
    }

    await db.transaction(async (tx) => {
      if (Object.keys(userUpdates).length > 0) {
        await tx
          .update(users)
          .set({ ...userUpdates, updatedAt: now })
          .where(eq(users.id, userId));
      }

      await tx
        .insert(chatSettings)
        .values({
          userId,
          callsPermission: chatPatch.callsPermission ?? "everyone",
          readReceipts: chatPatch.readReceipts ?? true,
          typingIndicators: chatPatch.typingIndicators ?? true,
          soundEnabled: chatPatch.soundEnabled ?? true,
          enterToSend: chatPatch.enterToSend ?? true,
          updatedAt: now,
        })
        .onConflictDoUpdate({
          target: chatSettings.userId,
          set: {
            ...chatPatch,
            updatedAt: now,
          },
        });
    });

    cacheStore.delete(userId);
    if (Object.keys(userUpdates).length > 0) {
      invalidateAuthCache(userId);
    }
    if (patch.showOnlineStatus === false) {
      realtimeHub.forceUserOffline(userId);
    }

    return this.getSettings(userId);
  }
}
