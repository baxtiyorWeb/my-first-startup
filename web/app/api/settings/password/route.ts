import { type NextRequest } from "next/server";
import { z } from "zod";
import { requireAuth } from "@/server/common/auth-guard";
import { successResponse, errorResponse } from "@/server/common/response";
import { AppError } from "@/server/common/errors";
import { db } from "@/server/db";
import { users, userSessions } from "@/server/db/schema";
import { and, eq, ne } from "drizzle-orm";
import { hashPassword, verifyPassword } from "@/server/common/crypto";
import { enforceRateLimit } from "@/server/common/rate-limiter";
import { invalidateAuthCache } from "@/server/common/server-cache";

const PasswordSchema = z.object({
  currentPassword: z.string().optional(),
  newPassword: z
    .string()
    .min(8, "Yangi parol kamida 8 ta belgidan iborat bo‘lishi kerak")
    .max(128, "Parol 128 ta belgidan oshmasligi kerak"),
});

export async function GET(req: NextRequest) {
  try {
    const authUser = await requireAuth(req);
    const [userRow] = await db
      .select({ passwordHash: users.passwordHash })
      .from(users)
      .where(eq(users.id, authUser.userId))
      .limit(1);

    return successResponse({ hasPassword: Boolean(userRow?.passwordHash) });
  } catch (error) {
    return errorResponse(error);
  }
}

export async function POST(req: NextRequest) {
  try {
    const authUser = await requireAuth(req);

    // Rate limit: max 5 attempts per 15 minutes per user
    enforceRateLimit(`pwd_change:${authUser.userId}`, 5, 900);

    const body = await req.json().catch(() => ({}));
    const parseResult = PasswordSchema.safeParse(body);

    if (!parseResult.success) {
      throw AppError.validation(
        "Parol ma’lumotlari noto‘g‘ri",
        parseResult.error.issues.map((e) => ({
          field: String(e.path[0] ?? ""),
          issue: e.message,
        }))
      );
    }

    const { currentPassword, newPassword } = parseResult.data;

    // Check user in database
    const [userRow] = await db
      .select({ passwordHash: users.passwordHash })
      .from(users)
      .where(eq(users.id, authUser.userId))
      .limit(1);

    if (userRow?.passwordHash) {
      if (!currentPassword) {
        throw AppError.badRequest("Eski parolni kiriting");
      }
      const isValid = await verifyPassword(currentPassword, userRow.passwordHash);
      if (!isValid) {
        throw AppError.badRequest("Eski parol noto‘g‘ri kiritildi");
      }
    }

    // Cryptographically hash the new password using scrypt with random salt
    const secureHashedPassword = await hashPassword(newPassword);

    await db.transaction(async (tx) => {
      await tx
        .update(users)
        .set({
          passwordHash: secureHashedPassword,
          updatedAt: new Date(),
        })
        .where(eq(users.id, authUser.userId));

      // Revoke all other active sessions on password change
      if (authUser.sessionId) {
        await tx
          .delete(userSessions)
          .where(
            and(
              eq(userSessions.userId, authUser.userId),
              ne(userSessions.id, authUser.sessionId)
            )
          );
      } else {
        await tx.delete(userSessions).where(eq(userSessions.userId, authUser.userId));
      }
    });

    invalidateAuthCache(authUser.userId);

    return successResponse({ message: "Parol muvaffaqiyatli saqlandi" });
  } catch (error) {
    return errorResponse(error);
  }
}
