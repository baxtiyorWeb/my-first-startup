import { type NextRequest } from "next/server";
import { z } from "zod";
import { handleGoogleAuth } from "@/server/modules/auth/auth.service";
import { getSessionCookieOptions } from "@/server/common/auth-guard";
import { successResponse, errorResponse } from "@/server/common/response";
import { AppError } from "@/server/common/errors";
import { enforceRateLimit } from "@/server/common/rate-limiter";
import { getClientIp } from "@/server/common/security";

const GoogleVerifySchema = z.object({
  idToken: z.string().min(1, "Google ID tokeni kiritilishi shart").max(8192),
  deviceName: z.string().max(100).optional(),
  platform: z.enum(["android", "ios", "web"]).optional(),
});

const VALID_GOOGLE_ISSUERS = new Set(["accounts.google.com", "https://accounts.google.com"]);

/**
 * Mobile and Programmatic Google Authentication Endpoint
 * POST /api/auth/google/verify
 *
 * Verifies the Google idToken issued by Android/iOS Google Sign-In SDK,
 * retrieves/creates the user in the database, and returns a signed 30-day JWT.
 */
export async function POST(req: NextRequest) {
  try {
    const clientIp = getClientIp(req);
    // Throttle unauthenticated token verification to protect the Google API quota.
    enforceRateLimit(`google_verify:${clientIp}`, 20, 600);

    const body = await req.json().catch(() => ({}));
    const parseResult = GoogleVerifySchema.safeParse(body);

    if (!parseResult.success) {
      throw AppError.validation(
        "Autentifikatsiya ma’lumotlari yaroqsiz",
        parseResult.error.issues.map((e) => ({
          field: String(e.path[0] ?? ""),
          issue: e.message,
        }))
      );
    }

    const { idToken } = parseResult.data;
    const isExplicitDevMockEnabled =
      process.env.NODE_ENV === "development" && process.env.ALLOW_DEV_MOCK_AUTH === "true";

    let googleProfile: {
      sub: string;
      email: string;
      name: string;
      picture?: string | null;
    };

    // 1. Explicit opt-in development mock for local automated testing only
    if (isExplicitDevMockEnabled && idToken.startsWith("dev-mock-token:")) {
      const email =
        idToken.replace("dev-mock-token:", "").trim().toLowerCase() || "test@thegogetters.uz";
      googleProfile = {
        sub: `dev-google-id-${email}`,
        email,
        name: email.split("@")[0],
        picture: null,
      };
    } else {
      // 2. Verify token with Google TokenInfo API (bounded timeout)
      const tokenInfoUrl = `https://oauth2.googleapis.com/tokeninfo?id_token=${encodeURIComponent(idToken)}`;
      const googleRes = await fetch(tokenInfoUrl, {
        method: "GET",
        signal: AbortSignal.timeout(8_000),
      });

      if (!googleRes.ok) {
        console.warn(`[AUTH GOOGLE VERIFY] Google token validation failed (HTTP ${googleRes.status})`);
        throw AppError.unauthorized("Google ID tokeni yaroqsiz yoki eskirgan");
      }

      const tokenPayload = await googleRes.json();

      // Verify issuer
      if (!tokenPayload.iss || !VALID_GOOGLE_ISSUERS.has(String(tokenPayload.iss))) {
        console.warn("[AUTH GOOGLE VERIFY] Invalid Google token issuer");
        throw AppError.unauthorized("Google token manbasi yaroqsiz");
      }

      // Check strict audience (`aud`) against configured Google OAuth client IDs.
      const allowedClientIds = [
        process.env.GOOGLE_AUTH_CLIENT_ID,
        process.env.GOOGLE_AUTH_MOBILE_CLIENT_ID,
        process.env.GOOGLE_AUTH_MOBILE_WEB_CLIENT_ID,
        process.env.GOOGLE_CLIENT_ID,
      ].filter(Boolean) as string[];

      if (allowedClientIds.length === 0) {
        console.error("[AUTH GOOGLE VERIFY] No GOOGLE_AUTH_* client ID configured");
        throw AppError.internal("Google autentifikatsiyasi sozlanmagan");
      }

      const tokenAud = typeof tokenPayload.aud === "string" ? tokenPayload.aud : "";
      if (!tokenAud || !allowedClientIds.includes(tokenAud)) {
        console.warn("[AUTH GOOGLE VERIFY] Token audience mismatch");
        throw AppError.unauthorized("Google token auditoriyasi mos kelmadi");
      }

      if (!tokenPayload.sub || !tokenPayload.email) {
        throw AppError.unauthorized("Google hisob ma’lumotlari to‘liq emas");
      }

      if (tokenPayload.email_verified !== true && tokenPayload.email_verified !== "true") {
        throw AppError.unauthorized("Google hisobidagi email manzil tasdiqlanmagan");
      }

      const email = String(tokenPayload.email).trim().toLowerCase();
      googleProfile = {
        sub: String(tokenPayload.sub),
        email,
        name: tokenPayload.name || email.split("@")[0],
        picture: tokenPayload.picture || null,
      };
    }

    // 3. Process user in database and generate session
    const { token, user } = await handleGoogleAuth({
      googleId: googleProfile.sub,
      email: googleProfile.email,
      name: googleProfile.name,
      avatarUrl: googleProfile.picture || null,
      meta: {
        ipAddress: clientIp !== "unknown" ? clientIp : null,
        userAgent: req.headers.get("user-agent"),
        deviceName: parseResult.data.deviceName,
        platform: parseResult.data.platform,
      },
    });

    const response = successResponse({
      token,
      user,
    });

    // 4. Also set HttpOnly cookie for hybrid clients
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
