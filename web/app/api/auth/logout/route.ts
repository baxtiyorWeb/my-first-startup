import { type NextRequest } from "next/server";
import { successResponse } from "@/server/common/response";
import {
  SESSION_COOKIE_NAME,
  getOptionalAuth,
  getSessionCookieOptions,
} from "@/server/common/auth-guard";
import { db } from "@/server/db";
import { userSessions } from "@/server/db/schema";
import { and, eq } from "drizzle-orm";
import { realtimeHub } from "@/server/modules/messages/realtime-hub";
import { invalidateAuthCache } from "@/server/common/server-cache";

export async function POST(req: NextRequest) {
  try {
    const authUser = await getOptionalAuth(req);
    if (authUser?.userId) {
      realtimeHub.forceUserOffline(authUser.userId);
      invalidateAuthCache(authUser.userId);
    }
    if (authUser?.sessionId && authUser?.userId) {
      await db
        .delete(userSessions)
        .where(
          and(
            eq(userSessions.id, authUser.sessionId),
            eq(userSessions.userId, authUser.userId)
          )
        );
    }
  } catch {
    // Ignore cleanup errors on logout
  }

  const response = successResponse({ message: "Muvaffaqiyatli chiqildi" });
  const cookieOpts = getSessionCookieOptions();
  response.cookies.set(SESSION_COOKIE_NAME, "", {
    httpOnly: cookieOpts.httpOnly,
    secure: cookieOpts.secure,
    sameSite: cookieOpts.sameSite,
    path: cookieOpts.path,
    maxAge: 0,
  });
  return response;
}
