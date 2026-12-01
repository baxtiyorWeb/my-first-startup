import crypto from "crypto";
import { NextResponse, type NextRequest } from "next/server";
import { handleGoogleAuth } from "@/server/modules/auth/auth.service";
import { getSessionCookieOptions } from "@/server/common/auth-guard";
import { DEFAULT_LOCALE, isValidLocale } from "@/lib/i18n/config";
import { getAppOrigin } from "@/server/common/origin";
import { getClientIp, redactErrorForLog } from "@/server/common/security";
import { checkRateLimit } from "@/server/common/rate-limiter";
import { AppError } from "@/server/common/errors";

function safeTimingEqual(a: string | undefined, b: string | null): boolean {
  if (!a || !b) return false;
  const bufA = Buffer.from(a, "utf8");
  const bufB = Buffer.from(b, "utf8");
  if (bufA.length !== bufB.length) return false;
  return crypto.timingSafeEqual(bufA, bufB);
}

function redirectWithCleanOauthCookie(url: string): NextResponse {
  const res = NextResponse.redirect(url);
  res.cookies.delete("gogetters_oauth_state");
  return res;
}

export async function GET(req: NextRequest) {
  const { searchParams } = new URL(req.url);
  const code = searchParams.get("code");
  const rawState = searchParams.get("state");
  const error = searchParams.get("error");

  const expectedStateNonce = req.cookies.get("gogetters_oauth_state")?.value;
  const origin = getAppOrigin(req);
  const clientIp = getClientIp(req);

  let locale = DEFAULT_LOCALE;
  let receivedNonce: string | null = null;

  if (rawState) {
    try {
      const decoded = JSON.parse(Buffer.from(rawState, "base64url").toString("utf-8"));
      if (decoded.locale && isValidLocale(decoded.locale)) {
        locale = decoded.locale;
      }
      if (typeof decoded.nonce === "string") {
        receivedNonce = decoded.nonce;
      }
    } catch {
      // Use default locale
    }
  }

  const limit = checkRateLimit(`google_callback:${clientIp}`, 30, 600);
  if (!limit.allowed) {
    return redirectWithCleanOauthCookie(`${origin}/${locale}/auth/login?error=rate_limited`);
  }

  // Constant-time anti-CSRF state nonce verification
  if (!safeTimingEqual(expectedStateNonce, receivedNonce)) {
    console.error("[GOOGLE AUTH CALLBACK] Anti-CSRF OAuth state verification failed");
    return redirectWithCleanOauthCookie(`${origin}/${locale}/auth/login?error=csrf_verification_failed`);
  }

  if (error || !code) {
    console.error("[GOOGLE AUTH CALLBACK] Error or missing code:", error);
    return redirectWithCleanOauthCookie(`${origin}/${locale}/auth/login?error=google_auth_failed`);
  }

  const clientId = process.env.GOOGLE_AUTH_CLIENT_ID || process.env.GOOGLE_CLIENT_ID;
  const clientSecret =
    process.env.GOOGLE_AUTH_CLIENT_SECRET || process.env.GOOGLE_AUTH__CLIENT_SECRET;

  if (!clientId || !clientSecret) {
    console.error("[GOOGLE AUTH CALLBACK] Missing Google OAuth credentials in environment");
    return redirectWithCleanOauthCookie(`${origin}/${locale}/auth/login?error=server_config_error`);
  }

  const redirectUri = `${origin}/api/auth/google/callback`;

  try {
    // 1. Exchange authorization code for tokens
    const tokenRes = await fetch("https://oauth2.googleapis.com/token", {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({
        code,
        client_id: clientId,
        client_secret: clientSecret,
        redirect_uri: redirectUri,
        grant_type: "authorization_code",
      }),
      signal: AbortSignal.timeout(8_000),
    });

    if (!tokenRes.ok) {
      console.error(`[GOOGLE AUTH CALLBACK] Token exchange failed (HTTP ${tokenRes.status})`);
      return redirectWithCleanOauthCookie(`${origin}/${locale}/auth/login?error=token_exchange_failed`);
    }

    const tokenData = await tokenRes.json();
    const accessToken = tokenData.access_token;

    // 2. Fetch user profile from Google UserInfo endpoint
    const userinfoRes = await fetch("https://www.googleapis.com/oauth2/v3/userinfo", {
      headers: { Authorization: `Bearer ${accessToken}` },
      signal: AbortSignal.timeout(8_000),
    });

    if (!userinfoRes.ok) {
      console.error(`[GOOGLE AUTH CALLBACK] Failed to fetch Google user info (HTTP ${userinfoRes.status})`);
      return redirectWithCleanOauthCookie(`${origin}/${locale}/auth/login?error=userinfo_failed`);
    }

    const googleProfile = await userinfoRes.json();

    if (!googleProfile.sub || !googleProfile.email) {
      console.error("[GOOGLE AUTH CALLBACK] Incomplete profile received from Google");
      return redirectWithCleanOauthCookie(`${origin}/${locale}/auth/login?error=incomplete_profile`);
    }

    if (googleProfile.email_verified !== true && googleProfile.email_verified !== "true") {
      console.warn("[GOOGLE AUTH CALLBACK] Rejected unverified Google email");
      return redirectWithCleanOauthCookie(`${origin}/${locale}/auth/login?error=email_not_verified`);
    }

    // 3. Process user in database and issue session
    const { token, user } = await handleGoogleAuth({
      googleId: googleProfile.sub,
      email: String(googleProfile.email).trim().toLowerCase(),
      name: googleProfile.name || String(googleProfile.email).split("@")[0],
      avatarUrl: googleProfile.picture || null,
      meta: {
        ipAddress: clientIp !== "unknown" ? clientIp : null,
        userAgent: req.headers.get("user-agent"),
        platform: "web",
      },
    });

    // 4. Set session cookie
    const cookieOpts = getSessionCookieOptions();
    const targetPath = user.isOnboarded ? `/${locale}/dashboard` : `/${locale}/onboarding`;
    const response = NextResponse.redirect(`${origin}${targetPath}`);

    response.cookies.set(cookieOpts.name, token, {
      httpOnly: cookieOpts.httpOnly,
      secure: cookieOpts.secure,
      sameSite: cookieOpts.sameSite,
      path: cookieOpts.path,
      maxAge: cookieOpts.maxAge,
    });

    response.cookies.delete("gogetters_oauth_state");

    return response;
  } catch (err) {
    if (err instanceof AppError && err.statusCode === 403) {
      return redirectWithCleanOauthCookie(`${origin}/${locale}/auth/login?error=account_suspended`);
    }
    console.error("[GOOGLE AUTH CALLBACK] Unexpected error:", redactErrorForLog(err));
    return redirectWithCleanOauthCookie(`${origin}/${locale}/auth/login?error=auth_internal_error`);
  }
}
