import dotenv from "dotenv";
import pg from "pg";

dotenv.config({ path: ".env" });
if (!process.env.DATABASE_URL) {
  dotenv.config({ path: "../.env" });
}

const { Pool } = pg;

/**
 * Forwarded sender attribution + persistent user chat_settings table.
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
        ADD COLUMN IF NOT EXISTS forwarded_from_id uuid REFERENCES users(id) ON DELETE SET NULL,
        ADD COLUMN IF NOT EXISTS forwarded_from_name varchar(120);
    `);

    await client.query(`
      CREATE TABLE IF NOT EXISTS chat_settings (
        user_id uuid PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
        calls_permission varchar(20) NOT NULL DEFAULT 'everyone',
        read_receipts boolean NOT NULL DEFAULT true,
        typing_indicators boolean NOT NULL DEFAULT true,
        sound_enabled boolean NOT NULL DEFAULT true,
        enter_to_send boolean NOT NULL DEFAULT true,
        updated_at timestamptz NOT NULL DEFAULT now()
      );
    `);

    await client.query("COMMIT");
    console.log("[MIGRATION] Chat settings and forward attribution columns ready.");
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
