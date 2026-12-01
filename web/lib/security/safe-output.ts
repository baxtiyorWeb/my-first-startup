/**
 * Client- & server-safe output escaping, URL validation, and input sanitization helpers.
 * Intentionally has zero relative imports so it can execute directly in both Next.js and Node native TS tests.
 */

/**
 * Serializes JSON-LD data safely for embedding inside `<script type="application/ld+json">`.
 * Escapes `<`, `>`, `&`, and JS line/paragraph separators to prevent `</script>` XSS breakouts.
 */
export function serializeJsonLd(data: unknown): string {
  return JSON.stringify(data)
    .replace(/</g, "\\u003c")
    .replace(/>/g, "\\u003e")
    .replace(/&/g, "\\u0026")
    .replace(/\u2028/g, "\\u2028")
    .replace(/\u2029/g, "\\u2029");
}

const SAFE_RASTER_DATA_IMAGE_REGEX =
  /^data:image\/(png|jpeg|jpg|webp|gif);base64,[A-Za-z0-9+/=]+$/i;

/**
 * Validates that a URL is safe to store and render in `<a href>` / `<img src>` / CSS `url()`.
 * Rejects `javascript:`, `vbscript:`, `file:`, `data:image/svg+xml`, and protocol-relative `//` URLs.
 */
export function isSafeHttpUrl(
  rawUrl: string,
  options: { allowRelative?: boolean; allowSafeDataImage?: boolean; maxDataLength?: number } = {}
): boolean {
  const { allowRelative = false, allowSafeDataImage = false, maxDataLength = 350_000 } = options;
  const trimmed = rawUrl.trim();
  if (!trimmed) return false;
  if (/[\u0000-\u001f\u007f]/.test(trimmed)) return false;

  if (allowRelative && trimmed.startsWith("/") && !trimmed.startsWith("//")) {
    return true;
  }

  if (allowSafeDataImage && trimmed.startsWith("data:")) {
    return trimmed.length <= maxDataLength && SAFE_RASTER_DATA_IMAGE_REGEX.test(trimmed);
  }

  try {
    const parsed = new URL(trimmed);
    return parsed.protocol === "http:" || parsed.protocol === "https:";
  } catch {
    return false;
  }
}

export const UUID_REGEX =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export function isValidUuid(value: unknown): value is string {
  return typeof value === "string" && UUID_REGEX.test(value.trim());
}

/**
 * Escapes PostgreSQL LIKE/ILIKE pattern wildcards so user-controlled text
 * is matched literally rather than acting as `%` or `_` wildcards.
 */
export function escapeLikePattern(input: string): string {
  return input.replace(/[\\%_]/g, (ch) => `\\${ch}`);
}

const RESERVED_ROLE_NAMES = new Set([
  "admin",
  "super_admin",
  "superadmin",
  "super admin",
  "administrator",
  "moderator",
  "system",
  "root",
  "staff",
]);

/**
 * Rejects privilege-like strings from user-editable profile/onboarding job title fields.
 */
export function isReservedRoleName(role: string): boolean {
  const normalized = role.trim().toLowerCase().replace(/\s+/g, "_");
  const collapsed = role.trim().toLowerCase().replace(/[\s_-]+/g, "");
  return (
    RESERVED_ROLE_NAMES.has(normalized) ||
    RESERVED_ROLE_NAMES.has(collapsed) ||
    normalized === "super_admin"
  );
}

/**
 * Redacts sensitive query params, bearer tokens, DB passwords, and Telegram bot paths from error messages/logs.
 */
export function redactSensitiveText(input: string): string {
  return input
    .replace(/([?&](?:merchant_token|token|access_token|id_token|key|api_key|secret|password|AccessKey)=)[^&\s"']+/gi, "$1[REDACTED]")
    .replace(/(\/bot)\d+:[A-Za-z0-9_-]+/g, "$1[REDACTED]")
    .replace(/(Bearer\s+)[A-Za-z0-9\-._~+/]+=*/gi, "$1[REDACTED]")
    .replace(/(postgres(?:ql)?:\/\/[^:\s]+:)[^@\s]+(@)/gi, "$1[REDACTED]$2");
}
