export interface RateLimitRecord {
  count: number;
  resetTime: number;
}

const MAX_RATE_LIMIT_ENTRIES = 20_000;

const globalLimiterHost = globalThis as unknown as {
  __getersRateLimitStore?: Map<string, RateLimitRecord>;
  __getersRateLimitTimer?: NodeJS.Timeout;
  __getersRateLimitLastSweep?: number;
};

const rateLimitStore =
  globalLimiterHost.__getersRateLimitStore ??
  (globalLimiterHost.__getersRateLimitStore = new Map<string, RateLimitRecord>());

// Clean up stale entries every 5 minutes without blocking graceful shutdown
if (typeof setInterval !== "undefined" && !globalLimiterHost.__getersRateLimitTimer) {
  const timer = setInterval(() => {
    const now = Date.now();
    for (const [key, record] of rateLimitStore.entries()) {
      if (now > record.resetTime) {
        rateLimitStore.delete(key);
      }
    }
    globalLimiterHost.__getersRateLimitLastSweep = now;
  }, 5 * 60 * 1000);
  if (typeof timer.unref === "function") {
    timer.unref();
  }
  globalLimiterHost.__getersRateLimitTimer = timer;
}

function evictOverflowEntries(now: number): void {
  if (rateLimitStore.size < MAX_RATE_LIMIT_ENTRIES) return;

  // Amortize full expired sweeps to at most once every 5s so key-flood DoS stays O(1)
  const lastSweep = globalLimiterHost.__getersRateLimitLastSweep ?? 0;
  if (now - lastSweep >= 5_000) {
    globalLimiterHost.__getersRateLimitLastSweep = now;
    for (const [key, record] of rateLimitStore.entries()) {
      if (now > record.resetTime) {
        rateLimitStore.delete(key);
      }
      if (rateLimitStore.size < MAX_RATE_LIMIT_ENTRIES) return;
    }
  }

  // Evict oldest FIFO entry in O(1)
  while (rateLimitStore.size >= MAX_RATE_LIMIT_ENTRIES) {
    const oldestKey = rateLimitStore.keys().next().value;
    if (oldestKey === undefined) break;
    rateLimitStore.delete(oldestKey);
  }
}

/**
 * Bounded in-memory rate limiter on globalThis.
 * Can be backed by Redis when scaling beyond a single Node.js instance.
 */
export function checkRateLimit(
  key: string,
  maxHits: number,
  windowSeconds: number
): { allowed: boolean; remaining: number; resetTime: number; retryAfterSeconds: number } {
  const now = Date.now();
  const windowMs = windowSeconds * 1000;
  const record = rateLimitStore.get(key);

  if (!record || now > record.resetTime) {
    if (record) rateLimitStore.delete(key);
    evictOverflowEntries(now);
    const resetTime = now + windowMs;
    rateLimitStore.set(key, {
      count: 1,
      resetTime,
    });
    return {
      allowed: true,
      remaining: Math.max(0, maxHits - 1),
      resetTime,
      retryAfterSeconds: windowSeconds,
    };
  }

  if (record.count >= maxHits) {
    return {
      allowed: false,
      remaining: 0,
      resetTime: record.resetTime,
      retryAfterSeconds: Math.max(1, Math.ceil((record.resetTime - now) / 1000)),
    };
  }

  record.count += 1;
  return {
    allowed: true,
    remaining: Math.max(0, maxHits - record.count),
    resetTime: record.resetTime,
    retryAfterSeconds: Math.max(1, Math.ceil((record.resetTime - now) / 1000)),
  };
}

export function getRateLimitStoreSize(): number {
  return rateLimitStore.size;
}
