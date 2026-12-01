import { redactSensitiveText } from "./security";

type LogLevel = "info" | "warn" | "error";

const SENSITIVE_KEY_PATTERN =
  /(password|pass|token|secret|authorization|cookie|api[-_]?key|access[-_]?key|merchant[-_]?token|private[-_]?key|jwt)/i;

function sanitizeValue(value: unknown, depth = 0): unknown {
  if (depth > 4) return "[Truncated]";
  if (value === null || value === undefined) return value;
  if (typeof value === "string") return redactSensitiveText(value);
  if (typeof value === "number" || typeof value === "boolean") return value;
  if (value instanceof Error) {
    return {
      name: value.name,
      message: redactSensitiveText(value.message),
    };
  }
  if (Array.isArray(value)) {
    return value.slice(0, 20).map((item) => sanitizeValue(item, depth + 1));
  }
  if (typeof value === "object") {
    const out: Record<string, unknown> = {};
    for (const [k, v] of Object.entries(value as Record<string, unknown>)) {
      if (SENSITIVE_KEY_PATTERN.test(k)) {
        out[k] = "[REDACTED]";
      } else {
        out[k] = sanitizeValue(v, depth + 1);
      }
    }
    return out;
  }
  return String(value);
}

function emit(level: LogLevel, scope: string, message: string, meta?: Record<string, unknown>) {
  const safeMsg = redactSensitiveText(message);
  const safeMeta = meta ? (sanitizeValue(meta) as Record<string, unknown>) : undefined;

  if (process.env.NODE_ENV === "production") {
    const entry = JSON.stringify({
      ts: new Date().toISOString(),
      level,
      scope,
      message: safeMsg,
      ...(safeMeta ? { meta: safeMeta } : {}),
    });
    if (level === "error") console.error(entry);
    else if (level === "warn") console.warn(entry);
    else console.info(entry);
    return;
  }

  const prefix = `[${scope}] ${safeMsg}`;
  if (level === "error") {
    if (safeMeta) console.error(prefix, safeMeta);
    else console.error(prefix);
  } else if (level === "warn") {
    if (safeMeta) console.warn(prefix, safeMeta);
    else console.warn(prefix);
  } else {
    if (safeMeta) console.info(prefix, safeMeta);
    else console.info(prefix);
  }
}

export const logger = {
  info: (scope: string, message: string, meta?: Record<string, unknown>) =>
    emit("info", scope, message, meta),
  warn: (scope: string, message: string, meta?: Record<string, unknown>) =>
    emit("warn", scope, message, meta),
  error: (scope: string, message: string, meta?: Record<string, unknown>) =>
    emit("error", scope, message, meta),
};
