import { desc, eq, or, sql } from "drizzle-orm";
import { db } from "@/server/db";
import { accountDeletionRequests, users } from "@/server/db/schema";
import { AppError } from "@/server/common/errors";
import { enforceRateLimit } from "@/server/common/rate-limiter";
import { invalidateAuthCache } from "@/server/common/server-cache";
import { realtimeHub } from "@/server/modules/messages/realtime-hub";

export type DeletionRequestStatus = "pending" | "completed" | "rejected";

export interface CreateDeletionRequestInput {
  identifier: string;
  reason?: string | null;
  ip: string;
  userId?: string | null;
}

/** @handle, email yoki telefon raqamni bir xil ko'rinishga keltiradi. */
export function normalizeIdentifier(value: string): string {
  return value.trim().replace(/^@/, "").toLowerCase();
}

export async function findUserByIdentifier(identifier: string) {
  const value = normalizeIdentifier(identifier);
  if (!value || /[%_\\]/.test(value)) return null;

  const withAt = `@${value}`;

  const [row] = await db
    .select({
      id: users.id,
      handle: users.handle,
      name: users.name,
      email: users.email,
      phone: users.phone,
    })
    .from(users)
    .where(
      or(
        eq(sql`LOWER(${users.email})`, value),
        eq(users.phone, value),
        eq(sql`LOWER(${users.handle})`, value),
        eq(sql`LOWER(${users.handle})`, withAt)
      )
    )
    .limit(1);

  return row ?? null;
}

export async function createAccountDeletionRequest(
  input: CreateDeletionRequestInput
): Promise<{ success: true; message: string }> {
  // Bir IP dan soatiga 5 tagacha so'rov — suiiste'molning oldini oladi.
  enforceRateLimit(`account_deletion_request:${input.ip}`, 5, 3600);

  const identifier = normalizeIdentifier(input.identifier);
  if (!identifier || identifier.length < 3 || /[%_\\]/.test(identifier)) {
    throw AppError.validation(
      "Email, telefon raqam yoki foydalanuvchi nomini to'g'ri kiriting"
    );
  }

  const matchedUser = await findUserByIdentifier(identifier);

  await db.insert(accountDeletionRequests).values({
    identifier,
    reason: input.reason?.trim() ? input.reason.trim().slice(0, 1000) : null,
    requestIp: input.ip.slice(0, 64),
    matchedUserId: matchedUser?.id ?? null,
  });

  // Hisob mavjudligini oshkor qilmaydigan umumiy javob.
  return {
    success: true,
    message:
      "So'rovingiz qabul qilindi. Hisob 30 kun ichida butunlay o'chiriladi va natija haqida xabar beriladi.",
  };
}

export async function listAccountDeletionRequests(limit = 100, offset = 0) {
  return db
    .select()
    .from(accountDeletionRequests)
    .orderBy(desc(accountDeletionRequests.createdAt))
    .limit(Math.min(Math.max(limit, 1), 200))
    .offset(Math.max(offset, 0));
}

export async function resolveAccountDeletionRequest(
  requestId: string,
  action: "approve" | "reject",
  adminNote?: string | null
) {
  const [request] = await db
    .select()
    .from(accountDeletionRequests)
    .where(eq(accountDeletionRequests.id, requestId))
    .limit(1);

  if (!request) {
    throw AppError.badRequest("O'chirish so'rovi topilmadi");
  }

  let deletedUserId: string | null = null;

  await db.transaction(async (tx) => {
    if (action === "approve") {
      // Only delete by exact matchedUserId or exact identifier (never wildcards)
      let targetUserId = request.matchedUserId;
      if (!targetUserId) {
        const user = await findUserByIdentifier(request.identifier);
        targetUserId = user?.id ?? null;
      }

      if (targetUserId) {
        const [deleted] = await tx
          .delete(users)
          .where(eq(users.id, targetUserId))
          .returning({ id: users.id });
        deletedUserId = deleted?.id ?? null;
      }
    }

    const noteParts = [adminNote?.trim()].filter(Boolean) as string[];
    if (deletedUserId) {
      noteParts.push(`[deleted_user_id:${deletedUserId}]`);
    }

    await tx
      .update(accountDeletionRequests)
      .set({
        status: action === "approve" ? "completed" : "rejected",
        // Must be NULL after user deletion so FK matched_user_id -> users(id) is not violated (23503)
        matchedUserId: action === "approve" && deletedUserId ? null : request.matchedUserId,
        adminNote: noteParts.length > 0 ? noteParts.join(" ").slice(0, 1000) : null,
        resolvedAt: new Date(),
      })
      .where(eq(accountDeletionRequests.id, requestId));
  });

  if (deletedUserId) {
    invalidateAuthCache(deletedUserId);
    realtimeHub.forceUserOffline(deletedUserId);
  }

  return {
    deletedUserId,
    message:
      action === "approve"
        ? deletedUserId
          ? "Hisob va unga bog'liq ma'lumotlar butunlay o'chirildi"
          : "So'rov yopildi: bu identifikatorga mos hisob topilmadi"
        : "So'rov rad etildi",
  };
}
