import { type NextRequest } from "next/server";
import {
  requireAuth,
  SESSION_COOKIE_NAME,
  getSessionCookieOptions,
} from "@/server/common/auth-guard";
import { successResponse, errorResponse } from "@/server/common/response";
import { AppError } from "@/server/common/errors";
import { db } from "@/server/db";
import { users, userSessions } from "@/server/db/schema";
import { eq } from "drizzle-orm";
import { enforceRateLimit } from "@/server/common/rate-limiter";
import { invalidateAuthCache } from "@/server/common/server-cache";
import { realtimeHub } from "@/server/modules/messages/realtime-hub";

function clearSessionCookie(
  response: ReturnType<typeof successResponse>,
  cookieOpts: ReturnType<typeof getSessionCookieOptions>
) {
  response.cookies.set(SESSION_COOKIE_NAME, "", {
    httpOnly: cookieOpts.httpOnly,
    secure: cookieOpts.secure,
    sameSite: cookieOpts.sameSite,
    path: cookieOpts.path,
    maxAge: 0,
  });
}

export async function POST(req: NextRequest) {
  try {
    const authUser = await requireAuth(req);

    // Rate limit: max 5 account action requests per 10 minutes per user
    enforceRateLimit(`account_action:${authUser.userId}`, 5, 600);

    const { action } = await req.json().catch(() => ({}));

    if (action === "deactivate") {
      await db.transaction(async (tx) => {
        await tx
          .update(users)
          .set({ isDeactivated: true, updatedAt: new Date() })
          .where(eq(users.id, authUser.userId));
        await tx.delete(userSessions).where(eq(userSessions.userId, authUser.userId));
      });

      invalidateAuthCache(authUser.userId);
      realtimeHub.forceUserOffline(authUser.userId);

      const response = successResponse({ message: "Hisob vaqtincha muzlatildi" });
      clearSessionCookie(response, getSessionCookieOptions());
      return response;
    }

    throw AppError.badRequest("Noto‘g‘ri amal ko‘rsatildi");
  } catch (error) {
    return errorResponse(error);
  }
}

export async function DELETE(req: NextRequest) {
  try {
    const authUser = await requireAuth(req);

    // Rate limit: max 3 delete attempts per 10 minutes per user
    enforceRateLimit(`account_delete:${authUser.userId}`, 3, 600);

    // Delete user account permanently (sessions cascade via FK)
    await db.delete(users).where(eq(users.id, authUser.userId));
    invalidateAuthCache(authUser.userId);
    realtimeHub.forceUserOffline(authUser.userId);

    const response = successResponse({ message: "Hisob butunlay o'chirildi" });
    clearSessionCookie(response, getSessionCookieOptions());
    return response;
  } catch (error) {
    return errorResponse(error);
  }
}
