import { SignJWT, jwtVerify } from "jose";
import { cookies } from "next/headers";
import { type NextRequest } from "next/server";
import { eq, sql } from "drizzle-orm";
import { AppError } from "./errors";
import { db } from "@/server/db";
import { userSessions, users } from "@/server/db/schema";
import { authSessionCache, type CachedAuthSessionState } from "./server-cache";
import { isValidUuid } from "./security";
import { getUserSecurityFlags } from "./user-security-columns";

export const SESSION_COOKIE_NAME = "gogetters_session";

let cachedJwtSecret: Uint8Array | null = null;

function getJwtSecret(): Uint8Array {
  if (cachedJwtSecret) return cachedJwtSecret;

  const secret = process.env.JWT_SECRET;
  if (!secret) {
    if (process.env.NODE_ENV === "production") {
      throw new Error("FATAL: JWT_SECRET environment variable must be set in production!");
    }
    console.warn(
      "[SECURITY WARNING] JWT_SECRET is not defined in environment variables. Using development fallback key."
    );
    cachedJwtSecret = new TextEncoder().encode(
      "gogetters_dev_only_jwt_signing_key_2026_min_32_chars"
    );
    return cachedJwtSecret;
  }

  if (process.env.NODE_ENV === "production" && secret.length < 32) {
    throw new Error("FATAL: JWT_SECRET must be at least 32 characters in production!");
  }

  cachedJwtSecret = new TextEncoder().encode(secret);
  return cachedJwtSecret;
}

export interface AuthUserPayload {
  userId: string;
  phone?: string | null;
  email?: string | null;
  handle: string;
  name: string;
  /** User-editable profile job title / profession (NOT an authorization privilege). */
  role: string;
  /** Server-authoritative RBAC role ('user' | 'moderator' | 'admin' | 'super_admin'). */
  systemRole?: string;
  avatarUrl?: string | null;
  isOnboarded: boolean;
  sessionId?: string;
}

/**
 * Sign a new JWT session token (valid for 30 days)
 */
export async function signSessionToken(payload: AuthUserPayload): Promise<string> {
  const safePayload: AuthUserPayload = {
    ...payload,
    systemRole: payload.systemRole || "user",
  };
  return await new SignJWT({ ...safePayload })
    .setProtectedHeader({ alg: "HS256" })
    .setIssuedAt()
    .setExpirationTime("30d")
    .sign(getJwtSecret());
}

/**
 * Verify token and extract payload
 */
export async function verifySessionToken(token: string): Promise<AuthUserPayload | null> {
  try {
    const { payload } = await jwtVerify(token, getJwtSecret(), {
      algorithms: ["HS256"],
    });
    if (typeof payload.userId !== "string" || !isValidUuid(payload.userId)) {
      return null;
    }
    return {
      userId: payload.userId,
      phone: (payload.phone as string) || null,
      email: (payload.email as string) || null,
      handle: (payload.handle as string) || "",
      name: (payload.name as string) || "",
      role: (payload.role as string) || "Go-getter",
      systemRole: (payload.systemRole as string) || "user",
      avatarUrl: (payload.avatarUrl as string) || null,
      isOnboarded: Boolean(payload.isOnboarded),
      sessionId: (payload.sessionId as string) || undefined,
    };
  } catch {
    return null;
  }
}

/**
 * Extract token from either Authorization header or HttpOnly Cookies.
 * Reads `req.cookies` synchronously when `req` is provided before falling back to `cookies()`.
 */
export async function getTokenFromRequest(req?: NextRequest): Promise<string | null> {
  if (req) {
    const authHeader = req.headers.get("authorization");
    if (authHeader?.startsWith("Bearer ")) {
      const bearer = authHeader.slice(7).trim();
      if (bearer) return bearer;
    }
    const reqCookie = req.cookies.get(SESSION_COOKIE_NAME)?.value;
    if (reqCookie) return reqCookie;
  }

  const cookieStore = await cookies();
  const sessionCookie = cookieStore.get(SESSION_COOKIE_NAME);
  return sessionCookie?.value || null;
}

/**
 * Guard that enforces authenticated session.
 * Verifies user existence, deactivation, suspension, live RBAC fields, and active session status
 * using short-lived LRU cache and consolidated queries on cache miss.
 */
async function verifyActiveUserAndSession(
  userId: string,
  sessionId?: string
): Promise<CachedAuthSessionState> {
  if (!isValidUuid(userId) || (sessionId && !isValidUuid(sessionId))) {
    return {
      userExists: false,
      isDeactivated: false,
      isSuspended: false,
      sessionExists: false,
      email: null,
      role: "Go-getter",
      systemRole: "user",
      isOnboarded: false,
    };
  }

  const cacheKey = `${userId}:${sessionId ?? "none"}`;
  const cached = authSessionCache.get(cacheKey);
  if (cached) return cached;

  const [[row], secFlags] = await Promise.all([
    db
      .select({
        email: users.email,
        role: users.role,
        isDeactivated: users.isDeactivated,
        isOnboarded: users.isOnboarded,
        sessionExists: sessionId
          ? sql<boolean>`EXISTS(
              SELECT 1 FROM ${userSessions}
              WHERE ${userSessions.id} = ${sessionId}::uuid
                AND ${userSessions.userId} = ${userId}::uuid
            )`
          : sql<boolean>`true`,
      })
      .from(users)
      .where(eq(users.id, userId))
      .limit(1),
    getUserSecurityFlags(userId),
  ]);

  const state: CachedAuthSessionState = {
    userExists: Boolean(row),
    isDeactivated: Boolean(row?.isDeactivated),
    isSuspended: secFlags.isSuspended,
    sessionExists: Boolean(row?.sessionExists),
    email: row?.email ?? null,
    role: row?.role ?? "Go-getter",
    systemRole: secFlags.systemRole || "user",
    isOnboarded: Boolean(row?.isOnboarded),
  };

  authSessionCache.set(cacheKey, state, 15_000);
  return state;
}

function applyLiveDbFields(user: AuthUserPayload, state: CachedAuthSessionState): AuthUserPayload {
  return {
    ...user,
    email: state.email ?? user.email ?? null,
    role: state.role || user.role,
    systemRole: state.systemRole || "user",
    isOnboarded: state.isOnboarded,
  };
}

export async function requireAuth(req?: NextRequest): Promise<AuthUserPayload> {
  const token = await getTokenFromRequest(req);
  if (!token) {
    throw AppError.unauthorized("Tizimga kirish talab qilinadi");
  }

  const user = await verifySessionToken(token);
  if (!user) {
    throw AppError.unauthorized("Sessiya eskirgan yoki yaroqsiz. Qaytadan kiring");
  }

  const state = await verifyActiveUserAndSession(user.userId, user.sessionId);
  if (user.sessionId && !state.sessionExists) {
    throw AppError.unauthorized("Ushbu seans boshqa qurilmadan yakunlangan. Qaytadan kiring");
  }
  if (!state.userExists) {
    throw AppError.unauthorized("Foydalanuvchi hisobi topilmadi");
  }
  if (state.isSuspended) {
    throw AppError.forbidden(
      "Hisobingiz qoidabuzarlik sababli vaqtincha yoki butunlay bloklangan."
    );
  }
  if (state.isDeactivated) {
    throw AppError.forbidden(
      "Hisobingiz vaqtincha muzlatilgan. Qayta faollashtirish uchun tizimga kiring."
    );
  }

  return applyLiveDbFields(user, state);
}

/**
 * Optional auth: returns user context if authenticated, or null for guests
 */
export async function getOptionalAuth(req?: NextRequest): Promise<AuthUserPayload | null> {
  const token = await getTokenFromRequest(req);
  if (!token) return null;

  const user = await verifySessionToken(token);
  if (!user) return null;

  const state = await verifyActiveUserAndSession(user.userId, user.sessionId);
  if (!state.userExists || state.isDeactivated || state.isSuspended) return null;
  if (user.sessionId && !state.sessionExists) return null;

  return applyLiveDbFields(user, state);
}

/**
 * Cookie options for secure production session
 */
export function getSessionCookieOptions() {
  const isProduction = process.env.NODE_ENV === "production";
  return {
    name: SESSION_COOKIE_NAME,
    httpOnly: true,
    secure: isProduction,
    sameSite: "lax" as const,
    path: "/",
    maxAge: 30 * 24 * 60 * 60, // 30 days
  };
}
