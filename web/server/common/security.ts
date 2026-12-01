import type { NextRequest } from "next/server";
import { redactSensitiveText } from "../../lib/security/safe-output";

export {
  serializeJsonLd,
  isSafeHttpUrl,
  UUID_REGEX,
  isValidUuid,
  escapeLikePattern,
  isReservedRoleName,
  redactSensitiveText,
} from "../../lib/security/safe-output";

const SAFE_IP_REGEX = /^[a-fA-F0-9:.]{3,45}$/;

/**
 * Extracts client IP safely behind reverse proxies (Vercel, Cloudflare, Nginx).
 * Prefers single-hop platform-overwritten headers before `x-forwarded-for`.
 */
export function getClientIp(req: NextRequest): string {
  const candidates = [
    req.headers.get("x-vercel-forwarded-for"),
    req.headers.get("cf-connecting-ip"),
    req.headers.get("x-real-ip"),
  ];

  for (const candidate of candidates) {
    if (!candidate) continue;
    const ip = candidate.split(",")[0]?.trim();
    if (ip && SAFE_IP_REGEX.test(ip)) return ip;
  }

  const xff = req.headers.get("x-forwarded-for");
  if (xff) {
    const parts = xff
      .split(",")
      .map((s) => s.trim())
      .filter((s) => SAFE_IP_REGEX.test(s));
    if (parts.length > 0) {
      // Behind a single trusted reverse proxy, the rightmost proxy-appended IP is
      // the true peer unless edge overwrites XFF; when 1 entry exists both match.
      return parts[parts.length - 1]!;
    }
  }

  return "unknown";
}

export function redactErrorForLog(err: unknown): string {
  if (err instanceof Error) {
    const base = `${err.name}: ${redactSensitiveText(err.message)}`;
    const cause = (err as { cause?: unknown }).cause;
    if (cause instanceof Error) {
      return `${base} (cause: ${redactSensitiveText(cause.message)})`;
    }
    return base;
  }
  return redactSensitiveText(String(err ?? "Unknown error"));
}
