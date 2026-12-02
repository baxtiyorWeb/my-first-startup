import { type NextRequest } from "next/server";
import { z } from "zod";
import { handleYulemdoAuth } from "@/server/modules/auth/auth.service";
import { AuthProvidersService } from "@/server/modules/auth/auth-providers.service";
import { getSessionCookieOptions } from "@/server/common/auth-guard";
import { successResponse, errorResponse } from "@/server/common/response";
import { AppError } from "@/server/common/errors";
import { enforceRateLimit } from "@/server/common/rate-limiter";
import { getClientIp } from "@/server/common/security";

export const dynamic = "force-dynamic";

const YulemdoAuthSchema = z.object({
  code: z.string().trim().min(1, "Avtorizatsiya kodi talab qilinadi").max(2048),
  redirectUri: z.string().url().max(512).optional(),
  deviceName: z.string().max(100).optional(),
  platform: z.enum(["android", "ios", "web"]).optional(),
});

/**
 * POST /api/auth/yulemdo
 * Exchanges a one-time Yulemdo authorization code server-side using client_secret,
 * fetches read-only user profile (id, email, first_name, last_name), and issues
 * a standard Geters JWT session + HttpOnly cookie.
 */
export async function POST(req: NextRequest) {
  try {
    const clientIp = getClientIp(req);
    enforceRateLimit(`yulemdo_auth:${clientIp}`, 20, 600);

    const enabled = await AuthProvidersService.isYulemdoEnabled();
    if (!enabled) {
      throw AppError.forbidden("Yulemdo orqali kirish hozircha o‘chirilgan");
    }

    const body = await req.json().catch(() => ({}));
    const parsed = YulemdoAuthSchema.safeParse(body);
    if (!parsed.success) {
      throw AppError.validation(
        "Yulemdo kirish ma’lumotlari yaroqsiz",
        parsed.error.issues.map((e) => ({
          field: String(e.path[0] ?? ""),
          issue: e.message,
        }))
      );
    }

    const cfg = AuthProvidersService.resolveYulemdoConfig();
    if (!cfg.configured) {
      console.error("[AUTH YULEMDO] YULEMDO_CLIENT_ID / YULEMDO_CLIENT_SECRET missing");
      throw AppError.internal("Yulemdo OAuth serverda hali sozlanmagan");
    }

    let effectiveRedirectUri = cfg.redirectUri;
    if (parsed.data.redirectUri) {
      try {
        const candidate = new URL(parsed.data.redirectUri);
        const configuredUrl = new URL(cfg.redirectUri);
        if (
          candidate.origin === configuredUrl.origin &&
          (candidate.pathname === "/api/auth/yulemdo/callback" ||
            candidate.pathname === "/yulemdo-callback.html")
        ) {
          effectiveRedirectUri = candidate.toString();
        }
      } catch {
        // Ignore invalid redirectUri override and stick to configured default.
      }
    }

    const yulemdoApiBase = (
      process.env.YULEMDO_API_BASE_URL || "https://api.yulemdo.uz"
    ).replace(/\/$/, "");

    const tokenRes = await fetch(`${yulemdoApiBase}/api/oauth/token`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        grant_type: "authorization_code",
        code: parsed.data.code,
        client_id: cfg.clientId,
        client_secret: cfg.clientSecret,
        redirect_uri: effectiveRedirectUri,
      }),
      signal: AbortSignal.timeout(10_000),
    });

    if (!tokenRes.ok) {
      const errBody = await tokenRes.text().catch(() => "");
      console.warn(
        `[AUTH YULEMDO] Token exchange failed (HTTP ${tokenRes.status}): ${errBody.slice(0, 300)}`
      );
      throw AppError.unauthorized("Yulemdo token almashinuvi amalga oshmadi");
    }

    const tokenPayload = (await tokenRes.json().catch(() => ({}))) as Record<
      string,
      unknown
    >;
    const accessToken =
      typeof tokenPayload.access_token === "string"
        ? tokenPayload.access_token.trim()
        : "";
    if (!accessToken) {
      throw AppError.unauthorized("Yulemdo access tokeni olinmadi");
    }

    const userRes = await fetch(`${yulemdoApiBase}/api/oauth/userinfo`, {
      method: "GET",
      headers: { Authorization: `Bearer ${accessToken}` },
      signal: AbortSignal.timeout(10_000),
    });

    if (!userRes.ok) {
      const errBody = await userRes.text().catch(() => "");
      console.warn(
        `[AUTH YULEMDO] Userinfo fetch failed (HTTP ${userRes.status}): ${errBody.slice(0, 300)}`
      );
      throw AppError.unauthorized("Yulemdo foydalanuvchi ma’lumotlarini olib bo‘lmadi");
    }

    const rawUserPayload = (await userRes.json().catch(() => ({}))) as Record<
      string,
      unknown
    >;
    const asRecord = (val: unknown): Record<string, unknown> | null =>
      val && typeof val === "object" && !Array.isArray(val)
        ? (val as Record<string, unknown>)
        : null;

    const nested =
      asRecord(rawUserPayload.user) ??
      asRecord(rawUserPayload.profile) ??
      asRecord(rawUserPayload.data) ??
      asRecord(tokenPayload.user) ??
      rawUserPayload;

    const readStr = (...keys: string[]): string => {
      for (const source of [nested, rawUserPayload]) {
        for (const k of keys) {
          const val = source[k];
          if (typeof val === "string" && val.trim().length > 0) {
            return val.trim();
          }
          if (typeof val === "number" && Number.isFinite(val)) {
            return String(val);
          }
        }
      }
      return "";
    };

    const yulemdoId = readStr("id", "sub", "user_id", "userId");
    const email = readStr("email").toLowerCase();
    const rawFullName = readStr("name");
    const nameParts = rawFullName ? rawFullName.split(/\s+/) : [];
    const firstName =
      readStr("first_name", "firstName", "given_name") || nameParts[0] || "";
    const lastName =
      readStr("last_name", "lastName", "family_name") ||
      (nameParts.length > 1 ? nameParts.slice(1).join(" ") : "");

    if (!yulemdoId || !email) {
      console.warn("[AUTH YULEMDO] Incomplete userinfo payload keys", {
        topKeys: Object.keys(rawUserPayload),
        nestedKeys: Object.keys(nested),
      });
      throw AppError.unauthorized("Yulemdo hisob ma’lumotlari to‘liq emas");
    }

    const { token, user } = await handleYulemdoAuth({
      yulemdoId,
      email,
      firstName: firstName || null,
      lastName: lastName || null,
      meta: {
        ipAddress: clientIp !== "unknown" ? clientIp : null,
        userAgent: req.headers.get("user-agent"),
        deviceName: parsed.data.deviceName,
        platform: parsed.data.platform,
      },
    });

    const response = successResponse({ token, user });
    const cookieOpts = getSessionCookieOptions();
    response.cookies.set(cookieOpts.name, token, {
      httpOnly: cookieOpts.httpOnly,
      secure: cookieOpts.secure,
      sameSite: cookieOpts.sameSite,
      path: cookieOpts.path,
      maxAge: cookieOpts.maxAge,
    });

    return response;
  } catch (error) {
    return errorResponse(error);
  }
}
