import dotenv from "dotenv";
import pg from "pg";

dotenv.config({ path: ".env" });
if (!process.env.DATABASE_URL) {
  dotenv.config({ path: "../.env" });
}

const { Pool } = pg;

/**
 * Adds nullable canonical rich-text `content_doc` JSONB column on `posts`.
 * Safe and idempotent; existing posts continue using `content` (TEXT) with zero data loss.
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
      ALTER TABLE "posts"
        ADD COLUMN IF NOT EXISTS "content_doc" JSONB;
    `);
    await client.query("COMMIT");
    console.log("Migration completed: posts.content_doc column is ready.");
  } catch (err) {
    await client.query("ROLLBACK").catch(() => null);
    console.error("Migration failed:", err);
    process.exitCode = 1;
  } finally {
    client.release();
    await pool.end();
  }
}

migrate();
