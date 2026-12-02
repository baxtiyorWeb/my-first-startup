import crypto from "crypto";
import { eq, sql } from "drizzle-orm";
import { db } from "@/server/db";
import { users, userSessions } from "@/server/db/schema";
import { AppError } from "@/server/common/errors";
import { signSessionToken, type AuthUserPayload } from "@/server/common/auth-guard";
import { generateRandomAvatar } from "@/lib/avatar";
import { getUserSecurityFlags } from "@/server/common/user-security-columns";
import { invalidateAuthCache } from "@/server/common/server-cache";

/**
 * Complete onboarding: save name, handle, role (display profession), bio
 */
export async function completeOnboarding(
  userId: string,
  data: { name: string; handle: string; role: string; bio?: string }
): Promise<AuthUserPayload> {
  const cleanHandle = data.handle.startsWith("@") ? data.handle.trim() : `@${data.handle.trim()}`;

  try {
    // Check if handle is already taken by another user (case-insensitive)
    const existing = await db
      .select({ id: users.id })
      .from(users)
      .where(eq(sql`LOWER(${users.handle})`, cleanHandle.toLowerCase()))
      .limit(1);

    if (existing.length > 0 && existing[0].id !== userId) {
      throw AppError.conflict("Ushbu @handle allaqachon band. Boshqa nom tanlang");
    }

    // Ensure the user has an avatar automatically assigned and saved in DB
    const [existingUser] = await db
      .select({ avatarUrl: users.avatarUrl })
      .from(users)
      .where(eq(users.id, userId))
      .limit(1);

    const autoAvatar = existingUser?.avatarUrl || generateRandomAvatar(cleanHandle);

    const [updated] = await db
      .update(users)
      .set({
        name: data.name.trim(),
        handle: cleanHandle,
        role: data.role.trim() || "Go-getter",
        bio: (data.bio || "").trim(),
        avatarUrl: autoAvatar,
        isOnboarded: true,
        updatedAt: new Date(),
      })
      .where(eq(users.id, userId))
      .returning();

    const secFlags = await getUserSecurityFlags(updated.id);

    return {
      userId: updated.id,
      phone: updated.phone || null,
      email: updated.email || null,
      handle: updated.handle,
      name: updated.name,
      role: updated.role,
      systemRole: secFlags.systemRole,
      avatarUrl: updated.avatarUrl || null,
      isOnboarded: true,
    };
  } catch (err) {
    if (err instanceof AppError) throw err;
    console.error("[AUTH] Error completing onboarding:", err);
    throw AppError.internal("Onboarding ma’lumotlarini saqlashda xatolik yuz berdi");
  }
}

/**
 * Handle Google OAuth authentication / registration:
 * 1. Finds user by googleId or normalized email
 * 2. Rejects admin-suspended accounts (never auto-reactivates them)
 * 3. Only auto-reactivates self-deactivated accounts
 * 4. Creates DB session and signs JWT session token
 */
export async function handleGoogleAuth(googleUser: {
  googleId: string;
  email: string;
  name: string;
  avatarUrl?: string | null;
  meta?: {
    ipAddress?: string | null;
    userAgent?: string | null;
    deviceName?: string | null;
    platform?: string | null;
  };
}): Promise<{ token: string; user: AuthUserPayload }> {
  const { googleId, name, avatarUrl, meta } = googleUser;
  const normalizedEmail = googleUser.email.trim().toLowerCase();
  const userAgent = (meta?.userAgent || "").slice(0, 100);
  const deviceName =
    meta?.deviceName?.trim() ||
    (meta?.platform === "android"
      ? "Android qurilmasi"
      : meta?.platform === "ios"
      ? "iOS qurilmasi"
      : "Brauzer seansi");

  // 1. Look for existing user with this googleId
  let existingUsers = await db
    .select()
    .from(users)
    .where(eq(users.googleId, googleId))
    .limit(1);

  // 2. If not found by googleId, check by normalized email
  if (existingUsers.length === 0 && normalizedEmail) {
    existingUsers = await db
      .select()
      .from(users)
      .where(eq(sql`LOWER(${users.email})`, normalizedEmail))
      .limit(1);

    if (existingUsers.length > 0) {
      const targetUser = existingUsers[0];
      const secFlags = await getUserSecurityFlags(targetUser.id);
      if (secFlags.isSuspended) {
        throw AppError.forbidden(
          "Hisobingiz qoidabuzarlik sababli bloklangan. Tizimga kirish mumkin emas."
        );
      }

      // Link googleId to existing account
      await db
        .update(users)
        .set({
          googleId,
          email: normalizedEmail,
          avatarUrl: targetUser.avatarUrl || avatarUrl || null,
          updatedAt: new Date(),
        })
        .where(eq(users.id, targetUser.id));
    }
  }

  let userRecord: AuthUserPayload;

  if (existingUsers.length > 0) {
    const u = existingUsers[0];
    const secFlags = await getUserSecurityFlags(u.id);

    // CRITICAL: Never auto-reactivate accounts suspended by moderators/admins
    if (secFlags.isSuspended) {
      throw AppError.forbidden(
        "Hisobingiz qoidabuzarlik sababli bloklangan. Tizimga kirish mumkin emas."
      );
    }

    // Automatically reactivate self-deactivated account upon fresh Google login
    if (u.isDeactivated) {
      await db
        .update(users)
        .set({ isDeactivated: false, updatedAt: new Date() })
        .where(eq(users.id, u.id));
      invalidateAuthCache(u.id);
    }

    const resolvedAvatar = u.avatarUrl || avatarUrl || generateRandomAvatar(u.handle);
    if (!u.avatarUrl && resolvedAvatar) {
      db.update(users)
        .set({ avatarUrl: resolvedAvatar, updatedAt: new Date() })
        .where(eq(users.id, u.id))
        .catch(() => {});
    }

    userRecord = {
      userId: u.id,
      phone: u.phone || null,
      email: (u.email || normalizedEmail).toLowerCase(),
      handle: u.handle,
      name: u.name,
      role: u.role,
      systemRole: secFlags.systemRole,
      avatarUrl: resolvedAvatar,
      isOnboarded: u.isOnboarded,
    };
  } else {
    // 3. Create new provisional user for Google sign-in
    const emailPrefix = normalizedEmail.split("@")[0].replace(/[^a-zA-Z0-9_]/g, "").slice(0, 15);
    const randomSuffix = crypto.randomBytes(3).toString("hex");
    const tempHandle = `@${emailPrefix || "user"}_${randomSuffix}`;
    const initialAvatar = avatarUrl || generateRandomAvatar(tempHandle);

    const [newUser] = await db
      .insert(users)
      .values({
        googleId,
        email: normalizedEmail,
        name: name.trim() || "Go-getter",
        handle: tempHandle,
        role: "Go-getter",
        avatarUrl: initialAvatar,
        isOnboarded: false, // New users MUST complete onboarding!
      })
      .returning();

    userRecord = {
      userId: newUser.id,
      phone: null,
      email: newUser.email,
      handle: newUser.handle,
      name: newUser.name,
      role: newUser.role,
      systemRole: "user",
      avatarUrl: newUser.avatarUrl,
      isOnboarded: false,
    };
  }

  // Create an active session in userSessions using the real request metadata
  const [createdSession] = await db
    .insert(userSessions)
    .values({
      userId: userRecord.userId,
      deviceName: deviceName.slice(0, 100),
      browser: userAgent || "Noma’lum qurilma",
      ipAddress: meta?.ipAddress?.slice(0, 50) || null,
      location: null,
      isCurrent: false,
      lastActiveAt: new Date(),
    })
    .returning();

  userRecord.sessionId = createdSession.id;

  // 4. Sign JWT session token
  const token = await signSessionToken(userRecord);
  return { token, user: userRecord };
}

/**
 * Handle Yulemdo OAuth authentication / registration (read-only profile: id, email, first_name, last_name).
 * Mirrors Google OAuth security rules: checks admin suspension, auto-reactivates self-deactivated accounts,
 * links by email if already registered, and signs a standard Geters JWT session.
 */
export async function handleYulemdoAuth(yulemdoUser: {
  yulemdoId: string;
  email: string;
  firstName?: string | null;
  lastName?: string | null;
  meta?: {
    ipAddress?: string | null;
    userAgent?: string | null;
    deviceName?: string | null;
    platform?: string | null;
  };
}): Promise<{ token: string; user: AuthUserPayload }> {
  const { yulemdoId, firstName, lastName, meta } = yulemdoUser;
  const normalizedEmail = yulemdoUser.email.trim().toLowerCase();
  const fullName = [firstName?.trim(), lastName?.trim()].filter(Boolean).join(" ").trim();
  const userAgent = (meta?.userAgent || "").slice(0, 100);
  const deviceName =
    meta?.deviceName?.trim() ||
    (meta?.platform === "android"
      ? "Android qurilmasi"
      : meta?.platform === "ios"
      ? "iOS qurilmasi"
      : "Brauzer seansi");

  // 1. Look up existing user by yulemdoId
  let existingUsers = await db
    .select()
    .from(users)
    .where(eq(users.yulemdoId, yulemdoId))
    .limit(1);

  // 2. Fall back to normalized email lookup and link yulemdoId
  if (existingUsers.length === 0 && normalizedEmail) {
    existingUsers = await db
      .select()
      .from(users)
      .where(eq(sql`LOWER(${users.email})`, normalizedEmail))
      .limit(1);

    if (existingUsers.length > 0) {
      const targetUser = existingUsers[0];
      const secFlags = await getUserSecurityFlags(targetUser.id);
      if (secFlags.isSuspended) {
        throw AppError.forbidden(
          "Hisobingiz qoidabuzarlik sababli bloklangan. Tizimga kirish mumkin emas."
        );
      }

      await db
        .update(users)
        .set({
          yulemdoId,
          email: normalizedEmail,
          updatedAt: new Date(),
        })
        .where(eq(users.id, targetUser.id));
    }
  }

  let userRecord: AuthUserPayload;

  if (existingUsers.length > 0) {
    const u = existingUsers[0];
    const secFlags = await getUserSecurityFlags(u.id);

    if (secFlags.isSuspended) {
      throw AppError.forbidden(
        "Hisobingiz qoidabuzarlik sababli bloklangan. Tizimga kirish mumkin emas."
      );
    }

    if (u.isDeactivated) {
      await db
        .update(users)
        .set({ isDeactivated: false, updatedAt: new Date() })
        .where(eq(users.id, u.id));
      invalidateAuthCache(u.id);
    }

    const resolvedAvatar = u.avatarUrl || generateRandomAvatar(u.handle);
    if (!u.avatarUrl && resolvedAvatar) {
      db.update(users)
        .set({ avatarUrl: resolvedAvatar, updatedAt: new Date() })
        .where(eq(users.id, u.id))
        .catch(() => {});
    }

    userRecord = {
      userId: u.id,
      phone: u.phone || null,
      email: (u.email || normalizedEmail).toLowerCase(),
      handle: u.handle,
      name: u.name,
      role: u.role,
      systemRole: secFlags.systemRole,
      avatarUrl: resolvedAvatar,
      isOnboarded: u.isOnboarded,
    };
  } else {
    const emailPrefix = normalizedEmail
      .split("@")[0]
      .replace(/[^a-zA-Z0-9_]/g, "")
      .slice(0, 15);
    const randomSuffix = crypto.randomBytes(3).toString("hex");
    const tempHandle = `@${emailPrefix || "user"}_${randomSuffix}`;
    const initialAvatar = generateRandomAvatar(tempHandle);

    const [newUser] = await db
      .insert(users)
      .values({
        yulemdoId,
        email: normalizedEmail,
        name: fullName || emailPrefix || "Go-getter",
        handle: tempHandle,
        role: "Go-getter",
        avatarUrl: initialAvatar,
        isOnboarded: false,
      })
      .returning();

    userRecord = {
      userId: newUser.id,
      phone: null,
      email: newUser.email,
      handle: newUser.handle,
      name: newUser.name,
      role: newUser.role,
      systemRole: "user",
      avatarUrl: newUser.avatarUrl,
      isOnboarded: false,
    };
  }

  const [createdSession] = await db
    .insert(userSessions)
    .values({
      userId: userRecord.userId,
      deviceName: deviceName.slice(0, 100),
      browser: userAgent || "Noma’lum qurilma",
      ipAddress: meta?.ipAddress?.slice(0, 50) || null,
      location: null,
      isCurrent: false,
      lastActiveAt: new Date(),
    })
    .returning();

  userRecord.sessionId = createdSession.id;

  const token = await signSessionToken(userRecord);
  return { token, user: userRecord };
}
