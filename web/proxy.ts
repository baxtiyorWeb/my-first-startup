import { NextResponse } from "next/server";
import type { NextRequest } from "next/server";
import { LOCALES, DEFAULT_LOCALE, isValidLocale } from "./lib/i18n/config";
import { evaluateApiOrigin } from "./lib/security/origin-guard";

const SESSION_COOKIE_NAME = "gogetters_session";

export function proxy(request: NextRequest) {
  const { pathname, search } = request.nextUrl;

  if (
    pathname === "/og" ||
    pathname.startsWith("/og/") ||
    pathname.startsWith("/.well-known/")
  ) {
    return NextResponse.next();
  }

  // Block admin panel and admin APIs in production unless explicitly enabled
  const isProduction = process.env.NODE_ENV === "production";
  const isExplicitlyAllowed = process.env.ENABLE_ADMIN_PANEL === "true";

  if (isProduction && !isExplicitlyAllowed) {
    if (pathname.startsWith("/api/admin")) {
      return NextResponse.json(
        { success: false, error: "Not found" },
        { status: 404 }
      );
    }
    if (pathname.includes("/dashboard/admin")) {
      return NextResponse.rewrite(new URL("/_not-found", request.url));
    }
  }

  // 0. Handle CORS and Preflight for all API routes safely
  if (pathname.startsWith("/api")) {
    const incomingReqId = request.headers.get("x-request-id")?.trim();
    const requestId =
      incomingReqId && /^[a-zA-Z0-9._-]{8,64}$/.test(incomingReqId)
        ? incomingReqId
        : crypto.randomUUID();

    const originCheck = evaluateApiOrigin({
      method: request.method,
      pathname,
      requestUrl: request.url,
      originHeader: request.headers.get("origin"),
      hostHeader: request.headers.get("host"),
      forwardedHostHeader: request.headers.get("x-forwarded-host"),
      forwardedProtoHeader: request.headers.get("x-forwarded-proto"),
      authorizationHeader: request.headers.get("authorization"),
      hasSessionCookie: request.cookies.has(SESSION_COOKIE_NAME),
    });

    const { origin, isAllowedOrigin: isAllowed, shouldBlockCsrf } = originCheck;

    // Defense-in-depth CSRF guard for cookie-authenticated API calls.
    // Same-origin requests, apex<->www siblings, configured origins, webhooks,
    // and Bearer-only mobile/API requests pass; cross-site forged origins are blocked.
    if (shouldBlockCsrf) {
      return NextResponse.json(
        {
          success: false,
          error: {
            code: "FORBIDDEN_ORIGIN",
            message: "So‘rov manbasi ruxsat etilmagan",
          },
        },
        { status: 403, headers: { "X-Request-Id": requestId } }
      );
    }

    // Handle OPTIONS preflight requests
    if (request.method === "OPTIONS") {
      const preflightHeaders: Record<string, string> = {
        "Access-Control-Allow-Methods": "GET, POST, PUT, PATCH, DELETE, OPTIONS",
        "Access-Control-Allow-Headers":
          "X-CSRF-Token, X-Requested-With, Accept, Accept-Version, Content-Length, Content-MD5, Content-Type, Date, X-Api-Version, Authorization, Idempotency-Key, X-Request-Id",
        "Access-Control-Max-Age": "86400",
        "X-Request-Id": requestId,
        Vary: "Origin",
      };

      if (isAllowed && origin) {
        preflightHeaders["Access-Control-Allow-Origin"] = origin;
        preflightHeaders["Access-Control-Allow-Credentials"] = "true";
      }

      return new NextResponse(null, {
        status: isAllowed || !origin ? 204 : 403,
        headers: preflightHeaders,
      });
    }

    const requestHeaders = new Headers(request.headers);
    requestHeaders.set("x-request-id", requestId);

    const response = NextResponse.next({ request: { headers: requestHeaders } });
    response.headers.set("X-Request-Id", requestId);
    if (isAllowed && origin) {
      response.headers.set("Access-Control-Allow-Origin", origin);
      response.headers.set("Access-Control-Allow-Credentials", "true");
      response.headers.set("Access-Control-Allow-Methods", "GET, POST, PUT, PATCH, DELETE, OPTIONS");
      response.headers.set(
        "Access-Control-Allow-Headers",
        "X-CSRF-Token, X-Requested-With, Accept, Accept-Version, Content-Length, Content-MD5, Content-Type, Date, X-Api-Version, Authorization, Idempotency-Key, X-Request-Id"
      );
      response.headers.set("Vary", "Origin");
    }
    return response;
  }

  // 1. Check if path starts with a supported locale
  const pathnameLocale = LOCALES.find(
    (locale) => pathname.startsWith(`/${locale}/`) || pathname === `/${locale}`
  );

  if (pathnameLocale) {
    // Already has locale
    const cookieLocale = request.cookies.get("gogetters_locale")?.value;
    const response = NextResponse.next();

    // Sync cookie if different
    if (cookieLocale !== pathnameLocale) {
      response.cookies.set("gogetters_locale", pathnameLocale, {
        path: "/",
        maxAge: 31536000,
        sameSite: "lax",
      });
    }

    return response;
  }

  // 2. Resolve preferred locale for requests without locale prefix
  const isLegalPath =
    pathname === "/privacy" ||
    pathname.startsWith("/privacy/") ||
    pathname === "/terms" ||
    pathname.startsWith("/terms/") ||
    pathname === "/account/delete" ||
    pathname.startsWith("/account/delete/") ||
    pathname === "/child-safety" ||
    pathname.startsWith("/child-safety/") ||
    pathname === "/guidelines" ||
    pathname.startsWith("/guidelines/");

  // Legal & policy pages default to English for Play Store, App Store & compliance
  let targetLocale = isLegalPath ? "en" : DEFAULT_LOCALE;

  const cookieLocale = request.cookies.get("gogetters_locale")?.value;
  if (!isLegalPath && cookieLocale && isValidLocale(cookieLocale)) {
    targetLocale = cookieLocale;
  } else if (!isLegalPath) {
    // Check accept-language header
    const acceptLang = request.headers.get("accept-language");
    if (acceptLang) {
      const lower = acceptLang.toLowerCase();
      if (lower.startsWith("ru") || lower.includes(",ru")) {
        targetLocale = "ru";
      } else if (lower.startsWith("en") || lower.includes(",en")) {
        targetLocale = "en";
      }
    }
  }

  // 3. Redirect to /[locale]/...
  const redirectUrl = new URL(
    `/${targetLocale}${pathname === "/" ? "" : pathname}${search}`,
    request.url
  );

  const response = NextResponse.redirect(redirectUrl);
  response.cookies.set("gogetters_locale", targetLocale, {
    path: "/",
    maxAge: 31536000,
    sameSite: "lax",
  });

  return response;
}

export const config = {
  matcher: [
    // 1. All API routes for CORS & OPTIONS preflights
    "/api/:path*",
    // 2. All pages except internal assets, OG images, and static files
    "/((?!_next/static|_next/image|favicon.ico|og(?:/|$)|.*\\..*).*)",
  ],
};
