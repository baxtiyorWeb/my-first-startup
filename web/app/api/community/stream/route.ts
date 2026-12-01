import { NextRequest } from "next/server";
import { eq } from "drizzle-orm";
import { requireAuth } from "@/server/common/auth-guard";
import { db } from "@/server/db";
import { users } from "@/server/db/schema";
import { realtimeHub } from "@/server/modules/messages/realtime-hub";

export const dynamic = "force-dynamic";
export const runtime = "nodejs";
export const maxDuration = 300;

const PING_CHUNK = new TextEncoder().encode(": ping\n\n");

/**
 * GET /api/community/stream
 * Authenticated SSE stream carrying community chat events.
 */
export async function GET(req: NextRequest) {
  let authUser;
  try {
    authUser = await requireAuth(req);
  } catch {
    return new Response(JSON.stringify({ error: "Unauthorized" }), {
      status: 401,
      headers: { "Content-Type": "application/json", "Cache-Control": "private, no-store" },
    });
  }

  const userId = authUser.userId;
  const [userPref] = await db
    .select({ showOnlineStatus: users.showOnlineStatus })
    .from(users)
    .where(eq(users.id, userId))
    .limit(1);

  const showOnlineStatus = userPref?.showOnlineStatus ?? true;

  let connectionId = "";
  let heartbeatInterval: NodeJS.Timeout | null = null;

  const cleanup = () => {
    if (heartbeatInterval) {
      clearInterval(heartbeatInterval);
      heartbeatInterval = null;
    }
    if (connectionId) {
      realtimeHub.unregisterClient(userId, connectionId);
      connectionId = "";
    }
  };

  const stream = new ReadableStream<Uint8Array>({
    start(controller) {
      connectionId = realtimeHub.registerClient(userId, controller, "community", {
        showOnlineStatus,
      });

      heartbeatInterval = setInterval(() => {
        try {
          controller.enqueue(PING_CHUNK);
        } catch {
          cleanup();
        }
      }, 20000);
      if (typeof heartbeatInterval.unref === "function") {
        heartbeatInterval.unref();
      }
    },
    cancel() {
      req.signal.removeEventListener("abort", cleanup);
      cleanup();
    },
  });

  req.signal.addEventListener("abort", cleanup, { once: true });

  return new Response(stream, {
    headers: {
      "Content-Type": "text/event-stream; charset=utf-8",
      "Cache-Control": "no-cache, no-transform, no-store",
      "Content-Encoding": "none",
      Connection: "keep-alive",
      "X-Accel-Buffering": "no",
    },
  });
}
