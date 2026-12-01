import { pool } from "@/server/db";
import { isValidUuid } from "./security";

interface UserSecurityColumnSupport {
  hasSystemRole: boolean;
  hasIsSuspended: boolean;
  hasSuspendedReason: boolean;
  hasSuspendedAt: boolean;
  checkedAt: number;
}

const globalSupportHost = globalThis as unknown as {
  __getersUserSecColSupport?: UserSecurityColumnSupport;
  __getersUserSecColCheckPromise?: Promise<UserSecurityColumnSupport> | null;
};

const SUPPORT_CACHE_TTL_MS = 5 * 60_000;

/**
 * Safely probes whether optional security columns (`system_role`, `is_suspended`, etc.)
 * exist on `users` so application code works cleanly both before and after
 * `migrate-security-perf.mjs` is applied to PostgreSQL.
 */
async function detectUserSecurityColumns(): Promise<UserSecurityColumnSupport> {
  const existing = globalSupportHost.__getersUserSecColSupport;
  if (existing && Date.now() - existing.checkedAt < SUPPORT_CACHE_TTL_MS) {
    return existing;
  }

  if (globalSupportHost.__getersUserSecColCheckPromise) {
    return globalSupportHost.__getersUserSecColCheckPromise;
  }

  globalSupportHost.__getersUserSecColCheckPromise = (async () => {
    try {
      const { rows } = await pool.query<{ column_name: string }>(
        `SELECT column_name
         FROM information_schema.columns
         WHERE table_schema = 'public'
           AND table_name = 'users'
           AND column_name IN ('system_role', 'is_suspended', 'suspended_reason', 'suspended_at')`
      );
      const cols = new Set(rows.map((r) => r.column_name));
      const support: UserSecurityColumnSupport = {
        hasSystemRole: cols.has("system_role"),
        hasIsSuspended: cols.has("is_suspended"),
        hasSuspendedReason: cols.has("suspended_reason"),
        hasSuspendedAt: cols.has("suspended_at"),
        checkedAt: Date.now(),
      };
      globalSupportHost.__getersUserSecColSupport = support;
      return support;
    } catch {
      return {
        hasSystemRole: false,
        hasIsSuspended: false,
        hasSuspendedReason: false,
        hasSuspendedAt: false,
        checkedAt: Date.now() - SUPPORT_CACHE_TTL_MS + 10_000,
      };
    } finally {
      globalSupportHost.__getersUserSecColCheckPromise = null;
    }
  })();

  return globalSupportHost.__getersUserSecColCheckPromise;
}

export interface UserSecurityFlags {
  systemRole: string;
  isSuspended: boolean;
}

export async function getUserSecurityFlags(userId: string): Promise<UserSecurityFlags> {
  if (!isValidUuid(userId)) {
    return { systemRole: "user", isSuspended: false };
  }

  const support = await detectUserSecurityColumns();
  if (!support.hasSystemRole && !support.hasIsSuspended) {
    return { systemRole: "user", isSuspended: false };
  }

  const selectCols: string[] = [];
  if (support.hasSystemRole) selectCols.push("system_role");
  if (support.hasIsSuspended) selectCols.push("is_suspended");

  try {
    const { rows } = await pool.query<{
      system_role?: string | null;
      is_suspended?: boolean | null;
    }>(`SELECT ${selectCols.join(", ")} FROM users WHERE id = $1::uuid LIMIT 1`, [userId]);

    const row = rows[0];
    return {
      systemRole: (row?.system_role || "user").toLowerCase(),
      isSuspended: Boolean(row?.is_suspended),
    };
  } catch {
    return { systemRole: "user", isSuspended: false };
  }
}

export async function setUserSuspended(
  userId: string,
  suspended: boolean,
  reason?: string | null
): Promise<void> {
  if (!isValidUuid(userId)) return;

  const support = await detectUserSecurityColumns();
  if (!support.hasIsSuspended) {
    await pool.query(
      `UPDATE users SET is_deactivated = $2, updated_at = NOW() WHERE id = $1::uuid`,
      [userId, suspended]
    );
    return;
  }

  const sets: string[] = [
    "is_suspended = $2",
    "is_deactivated = $2",
    "updated_at = NOW()",
  ];
  const params: unknown[] = [userId, suspended];

  if (support.hasSuspendedReason) {
    params.push(suspended ? (reason || "Moderator qarori").slice(0, 500) : null);
    sets.push(`suspended_reason = $${params.length}`);
  }
  if (support.hasSuspendedAt) {
    sets.push(suspended ? "suspended_at = NOW()" : "suspended_at = NULL");
  }

  await pool.query(
    `UPDATE users SET ${sets.join(", ")} WHERE id = $1::uuid`,
    params
  );
}
