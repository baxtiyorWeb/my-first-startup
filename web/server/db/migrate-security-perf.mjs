#!/usr/bin/env node
/**
 * Additive, Non-Destructive Security & Performance Migration for Geters PostgreSQL (Neon & Self-Hosted).
 *
 * Usage:
 *   node server/db/migrate-security-perf.mjs --dry-run   # Print SQL statements without connecting/mutating
 *   node server/db/migrate-security-perf.mjs             # Apply safely using DIRECT_DATABASE_URL || DIRECT_URL || DATABASE_URL
 *
 * Notes:
 * - Uses `CREATE INDEX CONCURRENTLY IF NOT EXISTS` outside transactions so production reads/writes are never locked.
 * - Requires a DIRECT (non-PgBouncer-transaction-pooler) connection for `CONCURRENTLY`.
 * - Adds `NOT VALID` CHECK constraints so full table locks are avoided; run `VALIDATE CONSTRAINT` during off-peak if desired.
 */
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const isDryRun = process.argv.includes("--dry-run");

function loadDotEnvIfNeeded() {
  if (process.env.DATABASE_URL || process.env.DIRECT_DATABASE_URL || process.env.DIRECT_URL) {
    return;
  }
  const envPaths = [
    path.resolve(__dirname, "../../.env"),
    path.resolve(__dirname, "../../../.env"),
  ];
  for (const envPath of envPaths) {
    if (!fs.existsSync(envPath)) continue;
    const raw = fs.readFileSync(envPath, "utf8");
    for (const line of raw.split(/\r?\n/)) {
      const trimmed = line.trim();
      if (!trimmed || trimmed.startsWith("#")) continue;
      const eqIdx = trimmed.indexOf("=");
      if (eqIdx <= 0) continue;
      const key = trimmed.slice(0, eqIdx).trim();
      let val = trimmed.slice(eqIdx + 1).trim();
      if ((val.startsWith('"') && val.endsWith('"')) || (val.startsWith("'") && val.endsWith("'"))) {
        val = val.slice(1, -1);
      }
      if (!process.env[key]) {
        process.env[key] = val;
      }
    }
    break;
  }
}

export const DDL_STATEMENTS = [
  // 0. Standard PostgreSQL extensions
  `CREATE EXTENSION IF NOT EXISTS pgcrypto`,
  `CREATE EXTENSION IF NOT EXISTS pg_trgm`,

  // 1. Security columns on users (decouples RBAC system_role & admin is_suspended from user-editable role/is_deactivated)
  `ALTER TABLE users ADD COLUMN IF NOT EXISTS system_role VARCHAR(20) NOT NULL DEFAULT 'user'`,
  `ALTER TABLE users ADD COLUMN IF NOT EXISTS is_suspended BOOLEAN NOT NULL DEFAULT false`,
  `ALTER TABLE users ADD COLUMN IF NOT EXISTS suspended_reason TEXT`,
  `ALTER TABLE users ADD COLUMN IF NOT EXISTS suspended_at TIMESTAMPTZ`,

  // 2. Payment replay protection: 1:1 provider + provider_transaction_id uniqueness
  `CREATE UNIQUE INDEX CONCURRENTLY IF NOT EXISTS idx_payment_transactions_provider_tx_uniq
    ON payment_transactions (provider, provider_transaction_id)
    WHERE provider_transaction_id IS NOT NULL`,

  // 3. Critical lookup, feed, notification, DM, community, and FK cascade indexes
  `CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_user_blocks_blocked_blocker
    ON user_blocks (blocked_id, blocker_id)`,

  `CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_posts_feed_published_created
    ON posts (created_at DESC)
    WHERE deleted_at IS NULL AND status = 'published'`,

  `CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_posts_feed_type_created
    ON posts (post_type, created_at DESC)
    WHERE deleted_at IS NULL AND status = 'published'`,

  `CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_posts_feed_category_created
    ON posts (category, created_at DESC)
    WHERE deleted_at IS NULL AND status = 'published'`,

  `CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_posts_author_active_created
    ON posts (author_id, created_at DESC)
    WHERE deleted_at IS NULL`,

  `CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_posts_shorts_created
    ON posts (created_at DESC)
    WHERE deleted_at IS NULL AND status = 'published'
      AND video_url IS NOT NULL
      AND video_duration_seconds IS NOT NULL
      AND video_duration_seconds > 0
      AND video_duration_seconds <= 60`,

  `CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_notifications_recipient_created
    ON notifications (recipient_id, created_at DESC)`,

  `CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_notifications_recipient_unread
    ON notifications (recipient_id)
    WHERE is_read = false`,

  `CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_notifications_actor_type_created
    ON notifications (actor_id, type, created_at DESC)`,

  `CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_comments_post_active_created
    ON comments (post_id, created_at ASC)
    WHERE deleted_at IS NULL`,

  `CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_comments_author_active
    ON comments (author_id)
    WHERE deleted_at IS NULL`,

  `CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_comment_likes_user
    ON comment_likes (user_id)`,

  `CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_messages_conv_active_created
    ON messages (conversation_id, created_at DESC)
    WHERE deleted_at IS NULL`,

  `CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_community_messages_active_created
    ON community_messages (community_id, created_at DESC)
    WHERE deleted_at IS NULL`,

  `CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_community_messages_attachments_gin
    ON community_messages USING gin (attachments jsonb_path_ops)
    WHERE deleted_at IS NULL`,

  `CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_media_url
    ON media (url)`,

  `CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_media_storage_path
    ON media (storage_path)
    WHERE storage_path IS NOT NULL`,

  `CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_media_bunny_video_id
    ON media (bunny_video_id)
    WHERE bunny_video_id IS NOT NULL`,

  `CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_media_type_created
    ON media (media_type, created_at DESC)`,

  `CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_reports_created_at
    ON reports (created_at DESC)`,

  `CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_reports_reporter
    ON reports (reporter_id)
    WHERE reporter_id IS NOT NULL`,

  `CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_payment_transactions_status_created
    ON payment_transactions (status, created_at DESC)`,

  `CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_payment_transactions_subscription
    ON payment_transactions (subscription_id)
    WHERE subscription_id IS NOT NULL`,

  `CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_user_subscriptions_active_user
    ON user_subscriptions (user_id, created_at DESC)
    WHERE status = 'active'`,

  `CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_post_views_viewed_at
    ON post_views (viewed_at)`,

  `CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_user_sessions_last_active
    ON user_sessions (last_active_at)`,

  `CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_users_active_verified_created
    ON users (verified DESC, created_at DESC)
    WHERE is_deactivated = false`,

  `CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_users_is_bot_created
    ON users (is_bot, created_at DESC)`,

  `CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_users_lower_email
    ON users (LOWER(email))
    WHERE email IS NOT NULL`,

  `CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_users_lower_handle
    ON users (LOWER(handle))`,

  `CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_bot_activities_bot_id
    ON bot_activities (bot_id)
    WHERE bot_id IS NOT NULL`,

  `CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_account_deletion_matched_user
    ON account_deletion_requests (matched_user_id)
    WHERE matched_user_id IS NOT NULL`,

  // 4. Trigram GIN indexes for ILIKE '%...%' search
  `CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_users_name_trgm
    ON users USING gin (name gin_trgm_ops)`,

  `CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_users_handle_trgm
    ON users USING gin (handle gin_trgm_ops)`,

  `CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_posts_title_trgm
    ON posts USING gin (title gin_trgm_ops)
    WHERE deleted_at IS NULL`,

  `CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_posts_content_trgm
    ON posts USING gin (content gin_trgm_ops)
    WHERE deleted_at IS NULL`,

  `CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_tags_name_trgm
    ON tags USING gin (name gin_trgm_ops)`,

  `CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_tags_slug_trgm
    ON tags USING gin (slug gin_trgm_ops)`,

  `CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_community_messages_content_trgm
    ON community_messages USING gin (content gin_trgm_ops)
    WHERE deleted_at IS NULL`,
];

export const GUARDRAIL_CONSTRAINTS = [
  {
    name: "chk_user_blocks_no_self",
    table: "user_blocks",
    sql: `ALTER TABLE user_blocks ADD CONSTRAINT chk_user_blocks_no_self CHECK (blocker_id <> blocked_id) NOT VALID`,
  },
  {
    name: "chk_posts_counts_non_negative",
    table: "posts",
    sql: `ALTER TABLE posts ADD CONSTRAINT chk_posts_counts_non_negative CHECK (likes_count >= 0 AND comments_count >= 0 AND shares_count >= 0 AND views_count >= 0) NOT VALID`,
  },
  {
    name: "chk_comments_likes_non_negative",
    table: "comments",
    sql: `ALTER TABLE comments ADD CONSTRAINT chk_comments_likes_non_negative CHECK (likes_count >= 0) NOT VALID`,
  },
];

async function run() {
  if (isDryRun) {
    console.log("[DRY-RUN] Additive Security & Performance Migration Plan:");
    for (const stmt of DDL_STATEMENTS) {
      console.log(`${stmt.trim()};`);
    }
    for (const c of GUARDRAIL_CONSTRAINTS) {
      console.log(`${c.sql};`);
    }
    console.log(`[DRY-RUN] Total statements: ${DDL_STATEMENTS.length + GUARDRAIL_CONSTRAINTS.length}`);
    return;
  }

  loadDotEnvIfNeeded();
  const rawUrl =
    process.env.DIRECT_DATABASE_URL ||
    process.env.DIRECT_URL ||
    process.env.DATABASE_URL;

  if (!rawUrl) {
    console.error("ERROR: DIRECT_DATABASE_URL, DIRECT_URL, or DATABASE_URL must be set.");
    process.exit(1);
  }

  // Prefer direct endpoint if Neon pooler URL was provided
  const connectionString = rawUrl.includes("-pooler.")
    ? rawUrl.replace("-pooler.", ".")
    : rawUrl;

  const { default: pg } = await import("pg");
  const requiresSsl =
    process.env.DB_SSL === "true" ||
    connectionString.includes("neon.tech") ||
    connectionString.includes("sslmode=require") ||
    connectionString.includes("sslmode=verify-full");

  const client = new pg.Client({
    connectionString,
    ssl: requiresSsl
      ? { rejectUnauthorized: process.env.DB_REJECT_UNAUTHORIZED !== "false" }
      : undefined,
  });

  await client.connect();
  console.log("[MIGRATE] Connected to PostgreSQL direct endpoint.");

  try {
    // Safety pre-check for duplicate provider transactions before creating unique index
    const dupCheck = await client.query(`
      SELECT provider, provider_transaction_id, count(*)::int AS cnt
      FROM payment_transactions
      WHERE provider_transaction_id IS NOT NULL
      GROUP BY provider, provider_transaction_id
      HAVING count(*) > 1
      LIMIT 5
    `);
    if (dupCheck.rows.length > 0) {
      console.warn(
        "[MIGRATE WARNING] Duplicate (provider, provider_transaction_id) rows detected. Skipping unique index idx_payment_transactions_provider_tx_uniq until resolved:",
        dupCheck.rows
      );
    }

    for (const stmt of DDL_STATEMENTS) {
      if (stmt.includes("idx_payment_transactions_provider_tx_uniq") && dupCheck.rows.length > 0) {
        continue;
      }
      await client.query(stmt);
    }

    for (const c of GUARDRAIL_CONSTRAINTS) {
      const existsRes = await client.query(
        `SELECT 1 FROM pg_constraint WHERE conname = $1 LIMIT 1`,
        [c.name]
      );
      if (existsRes.rows.length === 0) {
        await client.query(c.sql);
      }
    }

    console.log("[MIGRATE] All additive security & performance changes applied successfully.");
  } finally {
    await client.end();
  }
}

const isMain = process.argv[1] && path.resolve(process.argv[1]) === path.resolve(fileURLToPath(import.meta.url));
if (isMain) {
  run().catch((err) => {
    console.error("[MIGRATE FAILED]", err instanceof Error ? err.message : err);
    process.exit(1);
  });
}
