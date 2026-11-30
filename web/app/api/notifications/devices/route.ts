import { type NextRequest } from "next/server";
import { and, eq } from "drizzle-orm";
import { z } from "zod";
import { requireAuth } from "@/server/common/auth-guard";
import { AppError } from "@/server/common/errors";
import { errorResponse, successResponse } from "@/server/common/response";
import { db } from "@/server/db";
import { deviceTokens } from "@/server/db/schema";

const RegisterDeviceSchema = z.object({
  token: z.string().trim().min(20, "Qurilma tokeni juda qisqa").max(4096),
  platform: z.enum(["android", "ios", "web"]).default("android"),
  deviceId: z.string().trim().max(128).optional(),
  appVersion: z.string().trim().max(32).optional(),
});

export async function POST(req: NextRequest) {
  try {
    const authUser = await requireAuth(req);
    const body = await req.json().catch(() => ({}));
    const parsed = RegisterDeviceSchema.safeParse(body);

    if (!parsed.success) {
      throw AppError.validation("Noto‘g‘ri qurilma tokeni ma'lumotlari");
    }

    const { token, platform, deviceId, appVersion } = parsed.data;
    const now = new Date();

    const [saved] = await db
      .insert(deviceTokens)
      .values({
        userId: authUser.userId,
        token,
        platform,
        deviceId: deviceId || null,
        appVersion: appVersion || null,
        lastSeenAt: now,
        updatedAt: now,
      })
      .onConflictDoUpdate({
        target: deviceTokens.token,
        set: {
          userId: authUser.userId,
          platform,
          deviceId: deviceId || null,
          appVersion: appVersion || null,
          lastSeenAt: now,
          updatedAt: now,
        },
      })
      .returning({
        id: deviceTokens.id,
        platform: deviceTokens.platform,
        lastSeenAt: deviceTokens.lastSeenAt,
      });

    return successResponse({ device: saved });
  } catch (error) {
    return errorResponse(error);
  }
}

export async function DELETE(req: NextRequest) {
  try {
    const authUser = await requireAuth(req);
    const { searchParams } = new URL(req.url);
    let token = searchParams.get("token")?.trim();

    if (!token) {
      const body = await req.json().catch(() => ({}));
      if (typeof body?.token === "string") {
        token = body.token.trim();
      }
    }

    if (!token) {
      throw AppError.badRequest("Qurilma tokeni ko‘rsatilmadi");
    }

    await db
      .delete(deviceTokens)
      .where(
        and(
          eq(deviceTokens.token, token),
          eq(deviceTokens.userId, authUser.userId)
        )
      );

    return successResponse({ removed: true });
  } catch (error) {
    return errorResponse(error);
  }
}
