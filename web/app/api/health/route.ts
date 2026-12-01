import { NextRequest, NextResponse } from "next/server";
import { pool } from "@/server/db";

export const dynamic = "force-dynamic";
export const runtime = "nodejs";

/**
 * GET /api/health
 * - `?mode=live`: fast process liveness probe (no DB round trip)
 * - default (`readiness`): verifies PostgreSQL connectivity (`SELECT 1`) with latency and pool metrics
 */
export async function GET(req: NextRequest) {
  const mode = req.nextUrl.searchParams.get("mode");
  const basePayload = {
    status: "ok",
    uptimeSeconds: Math.round(process.uptime()),
    timestamp: new Date().toISOString(),
  };

  if (mode === "live") {
    return NextResponse.json(
      { success: true, data: basePayload },
      { status: 200, headers: { "Cache-Control": "no-store" } }
    );
  }

  const startedAt = performance.now();
  try {
    await Promise.race([
      pool.query("SELECT 1"),
      new Promise((_, reject) => {
        const t = setTimeout(() => reject(new Error("DB health check timeout")), 3000);
        if (typeof t.unref === "function") t.unref();
      }),
    ]);

    const dbLatencyMs = Math.round((performance.now() - startedAt) * 100) / 100;

    return NextResponse.json(
      {
        success: true,
        data: {
          ...basePayload,
          db: "ok",
          dbLatencyMs,
          pool: {
            total: pool.totalCount,
            idle: pool.idleCount,
            waiting: pool.waitingCount,
          },
        },
      },
      { status: 200, headers: { "Cache-Control": "no-store" } }
    );
  } catch {
    return NextResponse.json(
      {
        success: false,
        error: {
          code: "SERVICE_UNAVAILABLE",
          message: "Database readiness check failed",
        },
      },
      { status: 503, headers: { "Cache-Control": "no-store" } }
    );
  }
}
