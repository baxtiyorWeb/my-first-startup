import dotenv from "dotenv";
import pg from "pg";

dotenv.config({ path: ".env" });
if (!process.env.DATABASE_URL) {
  dotenv.config({ path: "../.env" });
}

const { Pool } = pg;

/**
 * Adds Yulemdo OAuth attribution column on users + persistent platform_settings table.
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
      ALTER TABLE users
        ADD COLUMN IF NOT EXISTS yulemdo_id varchar(255);
    `);

    await client.query(`
      CREATE UNIQUE INDEX IF NOT EXISTS idx_users_yulemdo_id
        ON users (yulemdo_id);
    `);

    await client.query(`
      CREATE TABLE IF NOT EXISTS platform_settings (
        key varchar(100) PRIMARY KEY,
        value jsonb NOT NULL,
        updated_by uuid REFERENCES users(id) ON DELETE SET NULL,
        updated_at timestamptz NOT NULL DEFAULT now()
      );
    `);

    await client.query(`
      INSERT INTO platform_settings (key, value)
      VALUES ('auth_yulemdo_enabled', '{"enabled": false}'::jsonb)
      ON CONFLICT (key) DO NOTHING;
    `);

    await client.query("COMMIT");
    console.log("[MIGRATION] Yulemdo OAuth column and platform_settings table ready.");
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
