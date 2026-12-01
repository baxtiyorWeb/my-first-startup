import "dotenv/config";
import pg from "pg";

const { Pool } = pg;

/**
 * Messaging v2: message editing, reactions and pinned messages.
 * Idempotent and safe to re-run.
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
      ALTER TABLE messages
        ADD COLUMN IF NOT EXISTS edited_at timestamptz;
    `);

    await client.query(`
      ALTER TABLE conversations
        ADD COLUMN IF NOT EXISTS pinned_message_id uuid,
        ADD COLUMN IF NOT EXISTS pinned_at timestamptz,
        ADD COLUMN IF NOT EXISTS pinned_by uuid;
    `);

    await client.query(`
      CREATE TABLE IF NOT EXISTS message_reactions (
        message_id uuid NOT NULL REFERENCES messages(id) ON DELETE CASCADE,
        user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        emoji varchar(16) NOT NULL,
        created_at timestamptz NOT NULL DEFAULT now(),
        PRIMARY KEY (message_id, user_id)
      );
      CREATE INDEX IF NOT EXISTS idx_message_reactions_message ON message_reactions (message_id);
    `);

    await client.query("COMMIT");
    console.log("[MIGRATION] Messaging v2 schema is ready.");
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
