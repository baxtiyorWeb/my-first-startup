import { drizzle } from "drizzle-orm/node-postgres";
import { Pool, type PoolConfig } from "pg";
import * as schema from "./schema";

const globalForDb = globalThis as unknown as {
  pool: Pool | undefined;
};

const isBuildPhase = process.env.NEXT_PHASE === "phase-production-build";
const isProduction = process.env.NODE_ENV === "production";

export function resolveDatabaseConnectionString(): string {
  const configured = process.env.DATABASE_URL?.trim();
  if (configured) return configured;

  if (isProduction && !isBuildPhase) {
    throw new Error(
      "FATAL: DATABASE_URL environment variable must be set in production!"
    );
  }

  return "postgres://postgres:postgres@localhost:5432/gogetters_db";
}

export function buildPgSslConfig(
  connectionString: string
): PoolConfig["ssl"] {
  const explicitSsl = process.env.DB_SSL?.trim().toLowerCase();
  if (explicitSsl === "false" || explicitSsl === "0") {
    return undefined;
  }

  const requiresSsl =
    explicitSsl === "true" ||
    explicitSsl === "1" ||
    connectionString.includes("neon.tech") ||
    connectionString.includes("sslmode=require") ||
    connectionString.includes("sslmode=verify-full") ||
    connectionString.includes("sslmode=verify-ca") ||
    connectionString.includes("amazonaws.com");

  if (!requiresSsl) return undefined;

  const shouldRejectUnauthorized = process.env.DB_REJECT_UNAUTHORIZED !== "false";
  const rawCa = process.env.DB_SSL_CA?.trim();
  const ca = rawCa ? rawCa.replace(/\\n/g, "\n") : undefined;

  return {
    rejectUnauthorized: shouldRejectUnauthorized,
    ...(ca ? { ca } : {}),
  };
}

function parsePositiveInt(raw: string | undefined, fallback: number): number {
  const n = Number(raw);
  return Number.isFinite(n) && n > 0 ? Math.floor(n) : fallback;
}

const connectionString = resolveDatabaseConnectionString();

export const pool =
  globalForDb.pool ??
  new Pool({
    connectionString,
    ssl: buildPgSslConfig(connectionString),
    max: parsePositiveInt(process.env.DB_POOL_MAX, isProduction ? 10 : 20),
    idleTimeoutMillis: parsePositiveInt(process.env.DB_IDLE_TIMEOUT_MS, 30_000),
    connectionTimeoutMillis: parsePositiveInt(process.env.DB_CONN_TIMEOUT_MS, 10_000),
    query_timeout: parsePositiveInt(process.env.DB_QUERY_TIMEOUT_MS, 15_000),
    keepAlive: true,
    keepAliveInitialDelayMillis: 10_000,
    application_name: "geters-backend",
  });

pool.on("error", (err) => {
  console.error(
    "[DATABASE] Unexpected error on idle PostgreSQL client:",
    err instanceof Error ? err.message : err
  );
});

// Cache unconditionally on globalThis to avoid duplicate pools across Next.js route chunks
globalForDb.pool = pool;

export const db = drizzle(pool, { schema });
export type Database = typeof db;
