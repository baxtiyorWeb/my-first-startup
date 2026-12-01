import { NextRequest, NextResponse } from "next/server";
import { eq } from "drizzle-orm";
import { db } from "@/server/db";
import { users, userSessions } from "@/server/db/schema";
import { enforceAdminGuard } from "@/server/common/admin-guard";
import { errorResponse } from "@/server/common/response";
import { AppError } from "@/server/common/errors";
import { isSafeHttpUrl, isValidUuid } from "@/server/common/security";
import { invalidateAuthCache } from "@/server/common/server-cache";
import { realtimeHub } from "@/server/modules/messages/realtime-hub";
import { setUserSuspended } from "@/server/common/user-security-columns";

const SAFE_ADMIN_USER_PROJECTION = {
  id: users.id,
  name: users.name,
  handle: users.handle,
  email: users.email,
  phone: users.phone,
  role: users.role,
  bio: users.bio,
  avatarUrl: users.avatarUrl,
  isBot: users.isBot,
  botPersona: users.botPersona,
  verified: users.verified,
  isDeactivated: users.isDeactivated,
  createdAt: users.createdAt,
  updatedAt: users.updatedAt,
};

export async function PATCH(
  req: NextRequest,
  { params }: { params: Promise<{ id: string }> }
) {
  const guardResponse = await enforceAdminGuard(req);
  if (guardResponse) return guardResponse;
  try {
    const { id } = await params;
    if (!isValidUuid(id)) {
      throw AppError.badRequest("Foydalanuvchi ID si noto‘g‘ri");
    }

    const body = await req.json().catch(() => ({}));
    const updateData: Partial<typeof users.$inferInsert> = {};

    if (typeof body.verified === "boolean") {
      updateData.verified = body.verified;
    }
    if (typeof body.role === "string" && body.role.trim()) {
      updateData.role = body.role.trim().slice(0, 150);
    }
    if (typeof body.isDeactivated === "boolean") {
      updateData.isDeactivated = body.isDeactivated;
    }
    if (typeof body.name === "string" && body.name.trim()) {
      updateData.name = body.name.trim().slice(0, 100);
    }
    if (typeof body.handle === "string" && body.handle.trim()) {
      const cleaned = body.handle.trim().replace(/^@/, "");
      updateData.handle = `@${cleaned}`.slice(0, 50);
    }
    if (typeof body.bio === "string") {
      updateData.bio = body.bio.trim().slice(0, 2000);
    }
    if (typeof body.avatarUrl === "string") {
      const trimmedAvatar = body.avatarUrl.trim();
      if (trimmedAvatar === "" || isSafeHttpUrl(trimmedAvatar, { allowRelative: true })) {
        updateData.avatarUrl = trimmedAvatar || null;
      } else {
        throw AppError.validation("Noto‘g‘ri avatar havolasi");
      }
    }
    if (typeof body.isBot === "boolean") {
      updateData.isBot = body.isBot;
    }
    if (typeof body.botPersona === "string") {
      updateData.botPersona = body.botPersona;
    }

    if (Object.keys(updateData).length === 0) {
      throw AppError.badRequest("Yangilanish uchun ma'lumot berilmadi");
    }

    updateData.updatedAt = new Date();

    const [updated] = await db
      .update(users)
      .set(updateData)
      .where(eq(users.id, id))
      .returning(SAFE_ADMIN_USER_PROJECTION);

    if (!updated) {
      throw AppError.notFound("Foydalanuvchi topilmadi");
    }

    if (body.isDeactivated === true) {
      await setUserSuspended(id, true, "Administrator tomonidan muzlatildi");
      await db.delete(userSessions).where(eq(userSessions.userId, id));
      realtimeHub.forceUserOffline(id);
    } else if (body.isDeactivated === false) {
      await setUserSuspended(id, false);
    }

    invalidateAuthCache(id);

    return NextResponse.json({
      success: true,
      message: "Foydalanuvchi muvaffaqiyatli yangilandi",
      data: updated,
    });
  } catch (error) {
    return errorResponse(error);
  }
}

export async function DELETE(
  req: NextRequest,
  { params }: { params: Promise<{ id: string }> }
) {
  const guardResponse = await enforceAdminGuard(req);
  if (guardResponse) return guardResponse;
  try {
    const { id } = await params;
    if (!isValidUuid(id)) {
      throw AppError.badRequest("Foydalanuvchi ID si noto‘g‘ri");
    }

    await db.delete(users).where(eq(users.id, id));
    invalidateAuthCache(id);
    realtimeHub.forceUserOffline(id);

    return NextResponse.json({
      success: true,
      message: "Foydalanuvchi o'chirildi",
    });
  } catch (error) {
    return errorResponse(error);
  }
}
