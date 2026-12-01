import "dotenv/config";
import pg from "pg";

const { Pool } = pg;

/**
 * Calling v1: authoritative 1:1 audio/video call sessions.
 * Idempotent and safe to re-run. Media never touches PostgreSQL.
 */
async function migrate() {
  const connectionString = process.env.DATABASE_URL;
  if (!connectionString) {
    throw new Error("DATABASE_URL environment variable is required");
  }

  const pool = new Pool({ connectionString });
  const client = await pool.connect();

  try {
    await client.query("BEGIN");

    await client.query(`
      CREATE TABLE IF NOT EXISTS calls (
        id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
        conversation_id uuid NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
        caller_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        callee_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        call_type varchar(10) NOT NULL CHECK (call_type IN ('audio', 'video')),
        status varchar(16) NOT NULL DEFAULT 'ringing'
          CHECK (status IN ('ringing', 'active', 'ended', 'rejected', 'cancelled', 'missed', 'failed')),
        room_name varchar(80) NOT NULL,
        ended_reason varchar(32),
        expires_at timestamptz NOT NULL,
        started_at timestamptz NOT NULL DEFAULT now(),
        answered_at timestamptz,
        ended_at timestamptz,
        created_at timestamptz NOT NULL DEFAULT now(),
        updated_at timestamptz NOT NULL DEFAULT now(),
        CONSTRAINT calls_no_self_call CHECK (caller_id <> callee_id)
      );
      CREATE UNIQUE INDEX IF NOT EXISTS idx_calls_room_name ON calls (room_name);
      CREATE INDEX IF NOT EXISTS idx_calls_caller_status ON calls (caller_id, status);
      CREATE INDEX IF NOT EXISTS idx_calls_callee_status ON calls (callee_id, status);
      CREATE INDEX IF NOT EXISTS idx_calls_created_at ON calls (created_at);
      CREATE INDEX IF NOT EXISTS idx_calls_expires ON calls (status, expires_at);

      -- A user can never be the caller of two live calls, nor the callee of two.
      CREATE UNIQUE INDEX IF NOT EXISTS idx_calls_live_caller
        ON calls (caller_id) WHERE status IN ('ringing', 'active');
      CREATE UNIQUE INDEX IF NOT EXISTS idx_calls_live_callee
        ON calls (callee_id) WHERE status IN ('ringing', 'active');
    `);

    await client.query("COMMIT");
    console.log("[MIGRATION] Calling v1 schema is ready.");
  } catch (error) {
    await client.query("ROLLBACK");
    throw error;
  } finally {
    client.release();
    await pool.end();
  }
}

migrate().catch((error) => {
  console.error("[MIGRATION ERROR]", error);
  process.exit(1);
});
