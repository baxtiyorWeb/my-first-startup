import { eq, and, desc, lt, inArray, sql } from "drizzle-orm";
import { db } from "@/server/db";
import {
  follows,
  notifications,
  notificationSettings,
  userBlocks,
  users,
} from "@/server/db/schema";
import { AppError } from "@/server/common/errors";
import { redactErrorForLog } from "@/server/common/security";
import { sendFcmPush } from "./fcm.service";

export interface NotificationItem {
  id: string;
  type: "like" | "comment" | "reply" | "follow" | "new_post";
  title: string;
  message: string;
  link: string;
  isRead: boolean;
  createdAt: string;
  actor?: {
    id: string;
    name: string;
    handle: string;
    avatarUrl?: string | null;
  };
}

const FANOUT_CHUNK_SIZE = 500;

/**
 * Send Web Push notification via OneSignal REST API (Non-blocking, bounded timeout)
 */
export async function sendOneSignalPush(
  recipientUserIds: string[],
  title: string,
  message: string,
  link: string
): Promise<{ success: boolean; error?: string }> {
  const appId = process.env.NEXT_PUBLIC_ONESIGNAL_APP_ID;
  const apiKey = process.env.ONESIGNAL_REST_API_KEY;

  if (!appId || !apiKey) {
    return { success: false, error: "OneSignal API kalitlari sozlanmagan" };
  }

  if (recipientUserIds.length === 0) return { success: true };

  const cleanApiKey = apiKey.trim().replace(/^Basic\s+/i, "").replace(/^Key\s+/i, "");
  const authHeader = `Key ${cleanApiKey}`;

  const appUrl = (process.env.NEXT_PUBLIC_APP_URL || "https://geters.uz").replace(/\/$/, "");
  const fullLink = link.startsWith("http")
    ? link
    : `${appUrl}${link.startsWith("/") ? "" : "/"}${link}`;
  const iconUrl = `${appUrl}/logo.png`;

  try {
    const payload = {
      app_id: appId,
      include_aliases: {
        external_id: recipientUserIds,
      },
      target_channel: "push",
      headings: { en: title, uz: title, ru: title },
      contents: { en: message, uz: message, ru: message },
      url: fullLink,
      web_url: fullLink,
      app_url: fullLink,
      chrome_web_icon: iconUrl,
      firefox_icon: iconUrl,
      large_icon: iconUrl,
    };

    const response = await fetch("https://onesignal.com/api/v1/notifications", {
      method: "POST",
      headers: {
        "Content-Type": "application/json; charset=utf-8",
        Authorization: authHeader,
      },
      body: JSON.stringify(payload),
      signal: AbortSignal.timeout(8_000),
    });

    if (!response.ok) {
      const errText = await response.text().catch(() => "");
      console.warn(`[ONESIGNAL PUSH WARNING] HTTP ${response.status}:`, errText.slice(0, 200));
      return { success: false, error: `OneSignal HTTP ${response.status}` };
    }

    const data = await response.json();
    if (data.errors && data.errors.length > 0) {
      console.warn(`[ONESIGNAL PUSH DISPATCH WARNING]:`, data.errors);
      return { success: false, error: data.errors.join(", "), ...data };
    }
    return { success: true, ...data };
  } catch (err: unknown) {
    console.error("[ONESIGNAL PUSH ERROR]:", redactErrorForLog(err));
    return { success: false, error: "Push yuborishda xatolik" };
  }
}

/**
 * Send admin/system alert to Telegram bot if TELEGRAM_BOT_TOKEN and target chat are configured.
 * Strictly for operational/moderation alerts — NEVER call with private DM or user-to-user content.
 */
export async function sendTelegramNotification(
  targetChatId: string | undefined,
  title: string,
  message: string,
  link: string
): Promise<boolean> {
  const token = process.env.TELEGRAM_BOT_TOKEN;
  const defaultChatId =
    process.env.TELEGRAM_NOTIFICATION_CHAT_ID || process.env.TELEGRAM_ADMIN_CHAT_ID;
  const chatId = targetChatId || defaultChatId;

  if (!token || !chatId) return false;

  const appUrl = (process.env.NEXT_PUBLIC_APP_URL || "https://www.geters.uz").replace(/\/$/, "");
  const fullLink = link.startsWith("http")
    ? link
    : `${appUrl}${link.startsWith("/") ? "" : "/"}${link}`;

  const text = `🔔 *${title}*\n\n${message}\n\n👉 [Platformada ko'rish](${fullLink})`;

  try {
    const res = await fetch(`https://api.telegram.org/bot${token}/sendMessage`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        chat_id: chatId,
        text,
        parse_mode: "Markdown",
        disable_web_page_preview: false,
      }),
      signal: AbortSignal.timeout(8_000),
    });
    return res.ok;
  } catch (err) {
    console.warn("[TELEGRAM_NOTIFY_ERROR]", redactErrorForLog(err));
    return false;
  }
}

/**
 * Smart Trigger Notification Helper with Aggregation & Anti-Spam Throttling
 */
export async function triggerNotification(input: {
  recipientId: string;
  actorId?: string;
  type: "like" | "comment" | "reply" | "follow" | "new_post" | "message";
  targetId?: string;
  targetType?: "post" | "comment" | "user";
  title: string;
  message: string;
  link: string;
}): Promise<void> {
  const { recipientId, actorId, type, targetId, targetType, title, message, link } = input;

  // 1. Never notify user of their own actions
  if (actorId && actorId === recipientId) return;

  try {
    // 2. Check user notification settings
    const [settings] = await db
      .select()
      .from(notificationSettings)
      .where(eq(notificationSettings.userId, recipientId))
      .limit(1);

    if (settings) {
      if (type === "like" && !settings.notifyLikes) return;
      if ((type === "comment" || type === "reply") && !settings.notifyComments) return;
      if (type === "follow" && !settings.notifyFollows) return;
      if (type === "new_post" && !settings.notifyNewPosts) return;
      if ((type as string) === "share" && !settings.notifyShares) return;
    }

    // 3. Smart Anti-Spam Aggregation for "like" & Throttling for "comment"/"reply"
    if (type === "like" && targetId) {
      const fifteenMinsAgo = new Date(Date.now() - 15 * 60 * 1000);
      const [existingLikeNotif] = await db
        .select({ id: notifications.id })
        .from(notifications)
        .where(
          and(
            eq(notifications.recipientId, recipientId),
            eq(notifications.type, "like"),
            eq(notifications.targetId, targetId),
            sql`${notifications.createdAt} >= ${fifteenMinsAgo}`
          )
        )
        .limit(1);

      if (existingLikeNotif) {
        await db
          .update(notifications)
          .set({
            message: `${message}`,
            isRead: false,
            createdAt: new Date(),
          })
          .where(eq(notifications.id, existingLikeNotif.id));
        return;
      }
    }

    let skipPushForComment = false;
    if ((type === "comment" || type === "reply") && targetId) {
      const fiveMinsAgo = new Date(Date.now() - 5 * 60 * 1000);
      const [recentCommentNotif] = await db
        .select({ id: notifications.id })
        .from(notifications)
        .where(
          and(
            eq(notifications.recipientId, recipientId),
            sql`(${notifications.type} = 'comment' OR ${notifications.type} = 'reply')`,
            eq(notifications.targetId, targetId),
            sql`${notifications.createdAt} >= ${fiveMinsAgo}`
          )
        )
        .limit(1);

      if (recentCommentNotif) {
        skipPushForComment = true;
      }
    }

    // 4. Insert In-App Notification
    await db.insert(notifications).values({
      recipientId,
      actorId: actorId || null,
      type,
      targetId: targetId || null,
      targetType: targetType || null,
      title,
      message,
      link,
      isRead: false,
    });

    // 5. Send Push via FCM + OneSignal (if pushEnabled and not throttled)
    if (!skipPushForComment && (!settings || settings.pushEnabled)) {
      sendFcmPush([recipientId], {
        title,
        body: message,
        link,
        type,
        targetId,
      }).catch(() => null);
      sendOneSignalPush([recipientId], title, message, link).catch(() => null);
    }
  } catch (err) {
    console.error("[NOTIFICATIONS] Error triggering notification:", redactErrorForLog(err));
  }
}

/**
 * Notify actual followers about a newly published post in bounded chunks.
 * Respects `author.isPrivate`, `userBlocks`, `isDeactivated`, and `notificationSettings`,
 * avoids pool-exhausting loops, and sends push notifications once per chunk.
 */
export async function notifyFollowersNewPost(
  authorId: string,
  postId: string,
  postTitleOrSnippet: string
): Promise<void> {
  try {
    const [author] = await db
      .select({
        id: users.id,
        name: users.name,
        handle: users.handle,
        isPrivate: users.isPrivate,
        isDeactivated: users.isDeactivated,
      })
      .from(users)
      .where(eq(users.id, authorId))
      .limit(1);

    if (!author || author.isDeactivated) return;

    // Select actual followers (non-bot, active, not blocked in either direction, not opted out)
    const recipientRows = await db
      .select({
        id: users.id,
        pushEnabled: notificationSettings.pushEnabled,
      })
      .from(follows)
      .innerJoin(users, eq(follows.followerId, users.id))
      .leftJoin(notificationSettings, eq(notificationSettings.userId, users.id))
      .where(
        and(
          eq(follows.followingId, authorId),
          eq(users.isBot, false),
          eq(users.isDeactivated, false),
          sql`${users.id} != ${authorId}`,
          sql`(${notificationSettings.notifyNewPosts} IS NULL OR ${notificationSettings.notifyNewPosts} = true)`,
          sql`NOT EXISTS (
            SELECT 1 FROM ${userBlocks}
            WHERE (${userBlocks.blockerId} = ${authorId}::uuid AND ${userBlocks.blockedId} = ${users.id})
               OR (${userBlocks.blockerId} = ${users.id} AND ${userBlocks.blockedId} = ${authorId}::uuid)
          )`
        )
      );

    if (recipientRows.length === 0) return;

    const tenMinsAgo = new Date(Date.now() - 10 * 60 * 1000);
    const [recentPostStats] = await db
      .select({ cnt: sql<number>`count(distinct ${notifications.targetId})::int` })
      .from(notifications)
      .where(
        and(
          eq(notifications.type, "new_post"),
          eq(notifications.actorId, authorId),
          sql`${notifications.createdAt} >= ${tenMinsAgo}`
        )
      );

    const priorBurst = recentPostStats?.cnt ?? 0;
    const isBurst = priorBurst > 0;
    const burstCount = priorBurst + 1;

    const plainSnippet = postTitleOrSnippet.replace(/<[^>]*>/g, "").trim().slice(0, 80);

    let pushTitle: string;
    let pushMessage: string;
    let pushLink: string;

    if (!isBurst) {
      pushTitle = `${author.name} yangi post ulashdi`;
      pushMessage = plainSnippet || "Yangi post bilan tanishing";
      pushLink = `/dashboard/posts/${postId}`;
    } else if (burstCount <= 5) {
      pushTitle = `${author.name} — ${burstCount} ta yangi post`;
      pushMessage = `So'nggi ${burstCount} ta post bilan tanishing`;
      pushLink = `/dashboard/u/${author.handle?.replace(/^@/, "")}`;
    } else if (burstCount <= 15) {
      pushTitle = `${author.name} — 5+ yangi post`;
      pushMessage = `Ko'p yangiliklar bor, ko'ring!`;
      pushLink = `/dashboard/u/${author.handle?.replace(/^@/, "")}`;
    } else {
      pushTitle = `Geters — Ko'plab yangi postlar`;
      pushMessage = `${author.name} va boshqalar faol. Lentaga qarang!`;
      pushLink = `/dashboard`;
    }

    const now = new Date();

    for (let i = 0; i < recipientRows.length; i += FANOUT_CHUNK_SIZE) {
      const chunk = recipientRows.slice(i, i + FANOUT_CHUNK_SIZE);
      const chunkIds = chunk.map((r) => r.id);
      const pushEnabledIds = chunk
        .filter((r) => r.pushEnabled !== false)
        .map((r) => r.id);

      if (isBurst) {
        // Bulk update existing recent burst notifications for this chunk
        await db
          .update(notifications)
          .set({
            title: pushTitle,
            message: pushMessage,
            link: pushLink,
            isRead: false,
            createdAt: now,
          })
          .where(
            and(
              inArray(notifications.recipientId, chunkIds),
              eq(notifications.type, "new_post"),
              eq(notifications.actorId, authorId),
              sql`${notifications.createdAt} >= ${tenMinsAgo}`
            )
          );
      } else {
        // Single bulk INSERT for all recipients in this chunk
        await db.insert(notifications).values(
          chunkIds.map((recipientId) => ({
            recipientId,
            actorId: authorId,
            type: "new_post",
            targetId: postId,
            targetType: "post",
            title: pushTitle,
            message: pushMessage,
            link: pushLink,
            isRead: false,
          }))
        );
      }

      if (pushEnabledIds.length > 0) {
        await Promise.allSettled([
          sendFcmPush(pushEnabledIds, {
            title: pushTitle,
            body: pushMessage,
            link: pushLink,
            type: "new_post",
            targetId: postId,
          }),
          sendOneSignalPush(pushEnabledIds, pushTitle, pushMessage, pushLink),
        ]);
      }
    }
  } catch (err) {
    console.error("[NOTIFICATIONS] Error notifying followers:", redactErrorForLog(err));
  }
}

/**
 * Get paginated notifications for logged-in user
 */
export async function getUserNotifications(
  userId: string,
  limit = 20,
  cursor?: string
): Promise<{ items: NotificationItem[]; nextCursor: string | null; unreadCount: number }> {
  try {
    const queryLimit = Math.min(Math.max(limit, 1), 50);
    const conditions = [eq(notifications.recipientId, userId)];

    if (cursor) {
      const parsedCursor = new Date(cursor);
      if (Number.isNaN(parsedCursor.getTime())) {
        throw AppError.badRequest("Noto'g'ri cursor parametri");
      }
      conditions.push(lt(notifications.createdAt, parsedCursor));
    }

    const [rows, [unreadRes]] = await Promise.all([
      db
        .select({
          id: notifications.id,
          type: notifications.type,
          title: notifications.title,
          message: notifications.message,
          link: notifications.link,
          isRead: notifications.isRead,
          createdAt: notifications.createdAt,
          actorId: users.id,
          actorName: users.name,
          actorHandle: users.handle,
          actorAvatarUrl: users.avatarUrl,
        })
        .from(notifications)
        .leftJoin(users, eq(notifications.actorId, users.id))
        .where(and(...conditions))
        .orderBy(desc(notifications.createdAt))
        .limit(queryLimit + 1),
      db
        .select({ val: sql<number>`count(*)::int` })
        .from(notifications)
        .where(and(eq(notifications.recipientId, userId), eq(notifications.isRead, false))),
    ]);

    const hasMore = rows.length > queryLimit;
    const items = hasMore ? rows.slice(0, queryLimit) : rows;
    const nextCursor = hasMore ? items[items.length - 1].createdAt.toISOString() : null;

    const formatted: NotificationItem[] = items.map((r) => ({
      id: r.id,
      type: r.type as NotificationItem["type"],
      title: r.title,
      message: r.message,
      link: r.link,
      isRead: r.isRead,
      createdAt: r.createdAt.toISOString(),
      actor: r.actorId
        ? {
            id: r.actorId,
            name: r.actorName!,
            handle: r.actorHandle!,
            avatarUrl: r.actorAvatarUrl,
          }
        : undefined,
    }));

    return {
      items: formatted,
      nextCursor,
      unreadCount: unreadRes?.val ?? 0,
    };
  } catch (err) {
    if (err instanceof AppError) throw err;
    console.error("[NOTIFICATIONS] Error getting user notifications:", redactErrorForLog(err));
    throw AppError.internal("Bildirishnomalarni yuklashda xatolik yuz berdi");
  }
}

/**
 * Get unread notification count for header badge
 */
export async function getUnreadCount(userId: string): Promise<number> {
  try {
    const [res] = await db
      .select({ val: sql<number>`count(*)::int` })
      .from(notifications)
      .where(and(eq(notifications.recipientId, userId), eq(notifications.isRead, false)));

    return res?.val ?? 0;
  } catch {
    return 0;
  }
}

/**
 * Mark single or all notifications as read (only touches unread rows)
 */
export async function markAsRead(userId: string, notificationId?: string): Promise<void> {
  try {
    if (notificationId) {
      await db
        .update(notifications)
        .set({ isRead: true })
        .where(
          and(
            eq(notifications.id, notificationId),
            eq(notifications.recipientId, userId),
            eq(notifications.isRead, false)
          )
        );
    } else {
      await db
        .update(notifications)
        .set({ isRead: true })
        .where(and(eq(notifications.recipientId, userId), eq(notifications.isRead, false)));
    }
  } catch (err) {
    if (err instanceof AppError) throw err;
    console.error("[NOTIFICATIONS] Error marking notification as read:", redactErrorForLog(err));
    throw AppError.internal("Bildirishnomani o‘qilgan deb belgilashda xatolik yuz berdi");
  }
}
