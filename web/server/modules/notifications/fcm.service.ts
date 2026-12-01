import { inArray } from "drizzle-orm";
import { importPKCS8, SignJWT } from "jose";
import { db } from "@/server/db";
import { deviceTokens } from "@/server/db/schema";

export interface FirebaseServiceAccountConfig {
  projectId: string;
  clientEmail: string;
  privateKey: string;
}

export interface FcmPushPayload {
  title: string;
  body: string;
  link: string;
  type?: string;
  targetId?: string;
  /** Extra opaque, non-sensitive data keys (FCM data values must be strings). */
  data?: Record<string, string>;
}

export interface FcmDispatchResult {
  success: boolean;
  configured: boolean;
  sent: number;
  pruned: number;
  error?: string;
}

const FCM_SCOPE = "https://www.googleapis.com/auth/firebase.messaging";
const OAUTH_TOKEN_URL = "https://oauth2.googleapis.com/token";
const TOKEN_REFRESH_MARGIN_MS = 120_000;
const BATCH_SIZE = 10;

let cachedAccessToken: {
  cacheKey: string;
  token: string;
  expiresAtMs: number;
} | null = null;

function normalizePrivateKey(rawKey: string): string {
  return rawKey.trim().replace(/\\n/g, "\n");
}

function tryParseServiceAccountJson(
  raw: string
): Partial<{
  project_id: string;
  projectId: string;
  client_email: string;
  clientEmail: string;
  private_key: string;
  privateKey: string;
}> | null {
  const trimmed = raw.trim();
  if (!trimmed) return null;

  try {
    if (trimmed.startsWith("{")) {
      return JSON.parse(trimmed);
    }
    const decoded = Buffer.from(trimmed, "base64").toString("utf8").trim();
    if (decoded.startsWith("{")) {
      return JSON.parse(decoded);
    }
  } catch {
    return null;
  }
  return null;
}

/**
 * Resolves Firebase service account credentials from either `FIREBASE_SERVICE_ACCOUNT_JSON`
 * (raw JSON or base64 JSON) or discrete `FIREBASE_*` environment variables.
 */
export function resolveFirebaseConfig(
  env: Record<string, string | undefined> = process.env
): FirebaseServiceAccountConfig | null {
  const jsonRaw = env.FIREBASE_SERVICE_ACCOUNT_JSON;
  if (jsonRaw) {
    const parsed = tryParseServiceAccountJson(jsonRaw);
    const projectId = (parsed?.project_id || parsed?.projectId || "").trim();
    const clientEmail = (parsed?.client_email || parsed?.clientEmail || "").trim();
    const privateKeyRaw = parsed?.private_key || parsed?.privateKey || "";
    const privateKey = normalizePrivateKey(privateKeyRaw);
    if (projectId && clientEmail && privateKey.includes("BEGIN")) {
      return { projectId, clientEmail, privateKey };
    }
  }

  const projectId = (env.FIREBASE_PROJECT_ID || "").trim();
  const clientEmail = (env.FIREBASE_CLIENT_EMAIL || "").trim();
  const privateKey = normalizePrivateKey(env.FIREBASE_PRIVATE_KEY || "");

  if (projectId && clientEmail && privateKey.includes("BEGIN")) {
    return { projectId, clientEmail, privateKey };
  }
  return null;
}

export function isFcmConfigured(
  env: Record<string, string | undefined> = process.env
): boolean {
  return resolveFirebaseConfig(env) !== null;
}

async function getFcmAccessToken(
  config: FirebaseServiceAccountConfig
): Promise<string> {
  const cacheKey = `${config.projectId}|${config.clientEmail}`;
  const now = Date.now();
  if (
    cachedAccessToken &&
    cachedAccessToken.cacheKey === cacheKey &&
    cachedAccessToken.expiresAtMs - TOKEN_REFRESH_MARGIN_MS > now
  ) {
    return cachedAccessToken.token;
  }

  const privateKey = await importPKCS8(config.privateKey, "RS256");
  const nowSec = Math.floor(now / 1000);
  const assertion = await new SignJWT({ scope: FCM_SCOPE })
    .setProtectedHeader({ alg: "RS256", typ: "JWT" })
    .setIssuer(config.clientEmail)
    .setSubject(config.clientEmail)
    .setAudience(OAUTH_TOKEN_URL)
    .setIssuedAt(nowSec)
    .setExpirationTime(nowSec + 3600)
    .sign(privateKey);

  const response = await fetch(OAUTH_TOKEN_URL, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion,
    }),
    signal: AbortSignal.timeout(8_000),
  });

  if (!response.ok) {
    const errText = await response.text().catch(() => "");
    throw new Error(`Google OAuth HTTP ${response.status}: ${errText}`);
  }

  const json = (await response.json()) as {
    access_token?: string;
    expires_in?: number;
  };
  if (!json.access_token) {
    throw new Error("Google OAuth access_token qaytarilmadi");
  }

  const expiresInMs = Math.max(60, json.expires_in ?? 3600) * 1000;
  cachedAccessToken = {
    cacheKey,
    token: json.access_token,
    expiresAtMs: now + expiresInMs,
  };
  return json.access_token;
}

function shouldPruneToken(status: number, bodyText: string): boolean {
  if (status === 404) return true;
  if (
    bodyText.includes("UNREGISTERED") ||
    bodyText.includes("messaging/registration-token-not-registered")
  ) {
    return true;
  }
  if (
    status === 400 &&
    (bodyText.includes("not a valid FCM") ||
      (bodyText.includes("INVALID_ARGUMENT") && bodyText.includes("fid")))
  ) {
    return true;
  }
  return false;
}

/**
 * Selects the FCM HTTP v1 `message` target key: `firebase_messaging` ^17.1.0
 * `register()`/`onRegistered` yields a Firebase Installation ID (~22 chars,
 * no `:`), whereas legacy registration tokens contain `:` or exceed 64 chars.
 */
export function buildFcmTarget(
  identifier: string
): { fid: string } | { token: string } {
  if (!identifier.includes(":") && identifier.length <= 64) {
    return { fid: identifier };
  }
  return { token: identifier };
}

/**
 * Sends Firebase Cloud Messaging HTTP v1 notifications to all registered devices
 * of `recipientUserIds` and automatically prunes stale/unregistered tokens.
 */
export async function sendFcmPush(
  recipientUserIds: string[],
  payload: FcmPushPayload
): Promise<FcmDispatchResult> {
  const config = resolveFirebaseConfig();
  if (!config) {
    return {
      success: false,
      configured: false,
      sent: 0,
      pruned: 0,
      error: "Firebase FCM sozlanmagan (.env da FIREBASE_* kalitlari yo‘q)",
    };
  }

  const uniqueUserIds = Array.from(new Set(recipientUserIds.filter(Boolean)));
  if (uniqueUserIds.length === 0) {
    return { success: true, configured: true, sent: 0, pruned: 0 };
  }

  try {
    const rows = await db
      .select({ token: deviceTokens.token })
      .from(deviceTokens)
      .where(inArray(deviceTokens.userId, uniqueUserIds));

    const tokens = Array.from(new Set(rows.map((r) => r.token).filter(Boolean)));
    if (tokens.length === 0) {
      return { success: true, configured: true, sent: 0, pruned: 0 };
    }

    const accessToken = await getFcmAccessToken(config);
    const endpoint = `https://fcm.googleapis.com/v1/projects/${encodeURIComponent(config.projectId)}/messages:send`;

    let sent = 0;
    const staleTokens: string[] = [];
    let lastError: string | undefined;

    for (let i = 0; i < tokens.length; i += BATCH_SIZE) {
      const batch = tokens.slice(i, i + BATCH_SIZE);
      const results = await Promise.allSettled(
        batch.map(async (token) => {
          const response = await fetch(endpoint, {
            method: "POST",
            headers: {
              "Content-Type": "application/json; charset=utf-8",
              Authorization: `Bearer ${accessToken}`,
            },
            signal: AbortSignal.timeout(8_000),
            body: JSON.stringify({
              message: {
                ...buildFcmTarget(token),
                notification: {
                  title: payload.title,
                  body: payload.body,
                },
                data: {
                  link: payload.link,
                  type: payload.type || "system",
                  targetId: payload.targetId || "",
                  ...(payload.data || {}),
                  click_action: "FLUTTER_NOTIFICATION_CLICK",
                },
                android: {
                  priority: "HIGH",
                  notification: {
                    channel_id: "geters_general",
                    sound: "default",
                  },
                },
                apns: {
                  payload: {
                    aps: {
                      sound: "default",
                    },
                  },
                },
              },
            }),
          });

          if (response.ok) {
            return { ok: true as const };
          }
          const errText = await response.text().catch(() => "");
          return {
            ok: false as const,
            status: response.status,
            errText,
            token,
          };
        })
      );

      for (const item of results) {
        if (item.status === "fulfilled") {
          if (item.value.ok) {
            sent++;
          } else {
            lastError = `FCM HTTP ${item.value.status}`;
            if (shouldPruneToken(item.value.status, item.value.errText)) {
              staleTokens.push(item.value.token);
            }
          }
        } else {
          lastError = item.reason?.message || "FCM dispatch failed";
        }
      }
    }

    if (staleTokens.length > 0) {
      await db
        .delete(deviceTokens)
        .where(inArray(deviceTokens.token, staleTokens))
        .catch(() => null);
    }

    return {
      success: sent > 0 || staleTokens.length === tokens.length,
      configured: true,
      sent,
      pruned: staleTokens.length,
      error: sent === 0 ? lastError : undefined,
    };
  } catch (err: unknown) {
    const message = err instanceof Error ? err.message : "FCM xatoligi";
    console.error("[FCM PUSH ERROR]:", err);
    return {
      success: false,
      configured: true,
      sent: 0,
      pruned: 0,
      error: message,
    };
  }
}
