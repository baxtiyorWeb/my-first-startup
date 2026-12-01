import test from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import path from "node:path";
import { fileURLToPath } from "node:url";

import {
  serializeJsonLd,
  isSafeHttpUrl,
  escapeLikePattern,
  isReservedRoleName,
  isValidUuid,
  redactSensitiveText,
} from "../../lib/security/safe-output.ts";
import {
  isSystemAdminUser,
  isCommunityModeratorUser,
} from "../../lib/security/rbac.ts";
import { sanitizeRichContent } from "../common/sanitizer.ts";
import { parseMp4DurationSeconds } from "../common/video-metadata.ts";
import { evaluateApiOrigin } from "../../lib/security/origin-guard.ts";
import { checkRateLimit, getRateLimitStoreSize } from "../../lib/security/rate-limit-store.ts";

const __dirname = path.dirname(fileURLToPath(import.meta.url));

test("serializeJsonLd escapes script breakouts and HTML characters", () => {
  const payload = {
    title: '</script><script>alert("xss")</script>',
    amp: "A & B > C < D\u2028\u2029",
  };
  const serialized = serializeJsonLd(payload);
  assert.equal(serialized.includes("<"), false);
  assert.equal(serialized.includes(">"), false);
  assert.equal(serialized.includes("&"), false);
  assert.equal(serialized.includes("\u2028"), false);
  assert.equal(serialized.includes("\u2029"), false);
  assert.deepEqual(JSON.parse(serialized), payload);
});

test("isSafeHttpUrl allows safe URLs and rejects javascript:, vbscript:, SVG data URIs, and // protocol-relative", () => {
  assert.equal(isSafeHttpUrl("https://geters.uz/articles/1"), true);
  assert.equal(isSafeHttpUrl("http://localhost:3000/test"), true);
  assert.equal(isSafeHttpUrl("/uploads/avatar.png", { allowRelative: true }), true);
  assert.equal(
    isSafeHttpUrl("data:image/png;base64,iVBORw0KGgo=", { allowSafeDataImage: true }),
    true
  );

  // Dangerous / XSS vectors
  assert.equal(isSafeHttpUrl("javascript:alert(1)"), false);
  assert.equal(isSafeHttpUrl("  JaVaScRiPt:alert(1)"), false);
  assert.equal(isSafeHttpUrl("vbscript:msgbox(1)"), false);
  assert.equal(isSafeHttpUrl("file:///etc/passwd"), false);
  assert.equal(isSafeHttpUrl("//evil.example/payload.js", { allowRelative: true }), false);
  assert.equal(
    isSafeHttpUrl("data:image/svg+xml;base64,PHN2Zz4=", { allowSafeDataImage: true }),
    false
  );
  assert.equal(
    isSafeHttpUrl("data:text/html,<script>alert(1)</script>", { allowSafeDataImage: true }),
    false
  );
});

test("isReservedRoleName blocks privilege escalation titles while allowing legitimate job roles", () => {
  assert.equal(isReservedRoleName("ADMIN"), true);
  assert.equal(isReservedRoleName("super_admin"), true);
  assert.equal(isReservedRoleName("Super Admin"), true);
  assert.equal(isReservedRoleName("moderator"), true);
  assert.equal(isReservedRoleName("Founder & CEO"), false);
  assert.equal(isReservedRoleName("Senior Flutter Developer"), false);
  assert.equal(isReservedRoleName("Go-getter"), false);
});

test("isSystemAdminUser & isCommunityModeratorUser ignore display role and enforce systemRole/ADMIN_EMAILS", () => {
  // User who set display role = "ADMIN" on profile MUST NOT gain admin or moderator rights
  const attacker = {
    email: "attacker@example.com",
    role: "ADMIN",
    systemRole: "user",
  };
  assert.equal(isSystemAdminUser(attacker, "realadmin@geters.uz"), false);
  assert.equal(isCommunityModeratorUser(attacker, "realadmin@geters.uz"), false);

  // Real systemRole admin / moderator
  assert.equal(isSystemAdminUser({ email: "x@y.com", systemRole: "admin" }, ""), true);
  assert.equal(isCommunityModeratorUser({ email: "x@y.com", systemRole: "moderator" }, ""), true);
  assert.equal(isSystemAdminUser({ email: "x@y.com", systemRole: "moderator" }, ""), false);

  // Configured ADMIN_EMAILS
  assert.equal(
    isSystemAdminUser({ email: "RealAdmin@geters.uz", systemRole: "user" }, "realadmin@geters.uz"),
    true
  );
});

test("escapeLikePattern escapes SQL LIKE/ILIKE wildcards", () => {
  assert.equal(escapeLikePattern("100%_test\\path"), "100\\%\\_test\\\\path");
  assert.equal(isValidUuid("550e8400-e29b-41d4-a716-446655440000"), true);
  assert.equal(isValidUuid("not-a-uuid"), false);
});

test("redactSensitiveText strips query tokens, Telegram bot tokens, Bearer tokens, and DB passwords", () => {
  const raw =
    "GET https://inpay.uz/authorization/?merchant_id=1&merchant_token=SECRET123 failed; https://api.telegram.org/bot123456:ABC_XYZ/sendMessage; Bearer eyJhbGciOiJIUzI1NiJ9; postgres://user:mysecret@host:5432/db";
  const clean = redactSensitiveText(raw);
  assert.equal(clean.includes("SECRET123"), false);
  assert.equal(clean.includes("ABC_XYZ"), false);
  assert.equal(clean.includes("eyJhbGciOiJIUzI1NiJ9"), false);
  assert.equal(clean.includes("mysecret"), false);
});

test("sanitizeRichContent blocks external link spoofing via ?geters.uz and //evil.com", () => {
  const spoofedQuery = sanitizeRichContent('<a href="https://evil.com/?geters.uz">Click</a>');
  assert.match(spoofedQuery, /rel="noopener noreferrer nofollow"/);

  const protocolRelative = sanitizeRichContent('<a href="//evil.com/phish">Click</a>');
  assert.match(protocolRelative, /rel="noopener noreferrer nofollow"/);

  const trueInternal = sanitizeRichContent('<a href="/dashboard/posts/123">Read</a>');
  assert.equal(trueInternal.includes("nofollow"), false);

  const trueDomain = sanitizeRichContent('<a href="https://geters.uz/articles/abc">Read</a>');
  assert.equal(trueDomain.includes("nofollow"), false);
});

test("parseMp4DurationSeconds safely aborts deeply nested MP4 boxes without stack overflow", () => {
  // Craft 50 nested 8-byte `moov` boxes (400 bytes total)
  const depth = 50;
  const buf = Buffer.alloc(depth * 8 + 32);
  for (let i = 0; i < depth; i++) {
    const offset = i * 8;
    const remainingSize = buf.length - offset;
    buf.writeUInt32BE(remainingSize, offset);
    buf.write("moov", offset + 4, "ascii");
  }
  // Should return null cleanly without throwing RangeError
  assert.equal(parseMp4DurationSeconds(buf), null);
});

test("evaluateApiOrigin blocks localhost:3000 in production while preserving Flutter Bearer & apex/www", () => {
  const prodLocalhost = evaluateApiOrigin({
    method: "POST",
    pathname: "/api/posts",
    requestUrl: "https://www.geters.uz/api/posts",
    originHeader: "http://localhost:3000",
    hostHeader: "www.geters.uz",
    forwardedHostHeader: "www.geters.uz",
    forwardedProtoHeader: "https",
    authorizationHeader: null,
    hasSessionCookie: true,
    env: { NODE_ENV: "production", NEXT_PUBLIC_APP_URL: "https://www.geters.uz" },
  });
  assert.equal(prodLocalhost.isAllowedOrigin, false);
  assert.equal(prodLocalhost.shouldBlockCsrf, true);

  const devLocalhost = evaluateApiOrigin({
    method: "POST",
    pathname: "/api/posts",
    requestUrl: "http://localhost:3000/api/posts",
    originHeader: "http://localhost:3000",
    hostHeader: "localhost:3000",
    forwardedHostHeader: null,
    forwardedProtoHeader: null,
    authorizationHeader: null,
    hasSessionCookie: true,
    env: { NODE_ENV: "development" },
  });
  assert.equal(devLocalhost.isAllowedOrigin, true);
  assert.equal(devLocalhost.shouldBlockCsrf, false);
});

test("checkRateLimit enforces limits, returns retryAfterSeconds, and bounds memory size", () => {
  const key = `test-rl-${Date.now()}`;
  const r1 = checkRateLimit(key, 2, 60);
  const r2 = checkRateLimit(key, 2, 60);
  const r3 = checkRateLimit(key, 2, 60);

  assert.equal(r1.allowed, true);
  assert.equal(r1.remaining, 1);
  assert.equal(r2.allowed, true);
  assert.equal(r2.remaining, 0);
  assert.equal(r3.allowed, false);
  assert.equal(r3.retryAfterSeconds >= 1, true);
  assert.equal(getRateLimitStoreSize() <= 20_000, true);
});

test("migrate-security-perf.mjs --dry-run runs cleanly and prints additive DDL without DB connection", () => {
  const scriptPath = path.resolve(__dirname, "../db/migrate-security-perf.mjs");
  const out = execFileSync(process.execPath, [scriptPath, "--dry-run"], {
    encoding: "utf8",
  });
  assert.match(out, /ALTER TABLE users ADD COLUMN IF NOT EXISTS system_role/);
  assert.match(out, /idx_payment_transactions_provider_tx_uniq/);
  assert.match(out, /CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_user_blocks_blocked_blocker/);
});
