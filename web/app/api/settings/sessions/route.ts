import { type NextRequest } from "next/server";
import { requireAuth } from "@/server/common/auth-guard";
import { successResponse, errorResponse } from "@/server/common/response";
import { AppError } from "@/server/common/errors";
import { db } from "@/server/db";
import { userSessions } from "@/server/db/schema";
import { eq, and, ne, desc } from "drizzle-orm";
import { getClientIp, isValidUuid } from "@/server/common/security";
import { invalidateAuthCache } from "@/server/common/server-cache";

export async function GET(req: NextRequest) {
  try {
    const authUser = await requireAuth(req);

    let rows = await db
      .select()
      .from(userSessions)
      .where(eq(userSessions.userId, authUser.userId))
      .orderBy(desc(userSessions.lastActiveAt))
      .limit(50);

    // If no sessions exist yet, create a fallback session record from real request metadata
    if (rows.length === 0) {
      const userAgent = (req.headers.get("user-agent") || "Noma’lum brauzer").slice(0, 100);
      const isMobile = /mobile|android|iphone|ipad/i.test(userAgent);
      const deviceName = isMobile ? "Mobil qurilma" : "Kompyuter";
      const browser = userAgent.includes("Chrome")
        ? "Google Chrome"
        : userAgent.includes("Firefox")
          ? "Mozilla Firefox"
          : userAgent.includes("Safari")
            ? "Safari"
            : "Brauzer";
      const clientIp = getClientIp(req);

      const [newSession] = await db
        .insert(userSessions)
        .values({
          userId: authUser.userId,
          deviceName,
          browser,
          ipAddress: clientIp !== "unknown" ? clientIp.slice(0, 50) : null,
          location: null,
          isCurrent: false,
          lastActiveAt: new Date(),
        })
        .returning();

      rows = [newSession];
    }

    // Map isCurrent dynamically based on the requesting token's sessionId
    const mappedRows = rows.map((s) => ({
      ...s,
      isCurrent: authUser.sessionId ? s.id === authUser.sessionId : false,
    }));

    return successResponse({ sessions: mappedRows });
  } catch (error) {
    return errorResponse(error);
  }
}

export async function DELETE(req: NextRequest) {
  try {
    const authUser = await requireAuth(req);
    const { searchParams } = new URL(req.url);
    const sessionId = searchParams.get("sessionId");

    if (sessionId) {
      if (!isValidUuid(sessionId)) {
        throw AppError.badRequest("Seans ID si noto‘g‘ri");
      }
      await db
        .delete(userSessions)
        .where(and(eq(userSessions.id, sessionId), eq(userSessions.userId, authUser.userId)));
    } else {
      if (authUser.sessionId) {
        await db
          .delete(userSessions)
          .where(
            and(
              eq(userSessions.userId, authUser.userId),
              ne(userSessions.id, authUser.sessionId)
            )
          );
      } else {
        await db.delete(userSessions).where(eq(userSessions.userId, authUser.userId));
      }
    }

    invalidateAuthCache(authUser.userId);

    return successResponse({ message: "Seanslar yakunlandi" });
  } catch (error) {
    return errorResponse(error);
  }
}
