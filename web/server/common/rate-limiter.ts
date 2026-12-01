import { AppError } from "./errors";
import { checkRateLimit, getRateLimitStoreSize } from "../../lib/security/rate-limit-store";

export { checkRateLimit, getRateLimitStoreSize };

/**
 * Enforce rate limit helper: throws AppError.rateLimited() if limit exceeded
 */
export function enforceRateLimit(key: string, maxHits: number, windowSeconds: number) {
  const result = checkRateLimit(key, maxHits, windowSeconds);
  if (!result.allowed) {
    throw AppError.rateLimited(
      `Juda ko‘p so‘rov yuborildi. Iltimos, ${result.retryAfterSeconds} soniyadan keyin qayta urinib ko‘ring.`
    );
  }
}
