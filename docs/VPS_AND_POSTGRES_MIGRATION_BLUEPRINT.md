# Geters VPS & Self-Hosted PostgreSQL Migration Blueprint

## 1. Architecture Topology (Target VPS Stack)

```text
Internet
  └── DNS + TLS (Let's Encrypt / Cloudflare)
        └── Nginx Reverse Proxy (:443 -> 127.0.0.1:3000)
              ├── /api/messages/stream & /api/community/stream (SSE, proxy_buffering off)
              ├── /api/health (liveness & readiness probe)
              └── Next.js 16 Node.js Standalone Server (127.0.0.1:3000, non-root user)
                    ├── Pooled DB Connections (DATABASE_URL -> PgBouncer :6432 or PG :5432)
                    ├── Direct DB Connection (DIRECT_DATABASE_URL -> PG :5432 for LISTEN/NOTIFY & migrations)
                    └── Object Storage (Bunny.net Storage & Pull Zone CDN)
```

---

## 2. Database Provider Independence Assessment

| Component | Current Status | VPS Portability |
|---|---|---|
| **Driver & ORM** | `pg` (`node-postgres` ^8.23) + `drizzle-orm/node-postgres` | **100% Portable** — Zero `@neondatabase/serverless` or Neon HTTP coupling. |
| **Extensions** | `pgcrypto` (optional on PG 13+), `pg_trgm` (`postgresql-contrib`) | **100% Standard PostgreSQL**. |
| **PgBouncer Transaction Pooling** | No named prepared statements, no `SET LOCAL`, no temp tables, no advisory locks | **Safe on PgBouncer** for `DATABASE_URL` API traffic. |
| **Realtime `LISTEN/NOTIFY`** | Uses `DIRECT_DATABASE_URL \|\| DIRECT_URL` for `LISTEN`, shared `pool` for `pg_notify` | **VPS-Ready** — Set `DIRECT_DATABASE_URL` directly to `:5432` when PgBouncer sits in front of `DATABASE_URL`. |
| **SSL Configuration** | `buildPgSslConfig()` supports `DB_SSL=true\|false`, `DB_REJECT_UNAUTHORIZED`, and `DB_SSL_CA` | **Provider-Independent** — No Neon hostname lock-in. |
| **File Storage** | Bunny.net Storage & Stream APIs (`web/server/common/storage.ts`) | **Provider-Independent** — No local ephemeral disk dependency. |
| **Multi-Instance Scaling** | `rateLimitStore`, `TtlLruCache`, and SSE presence are in-memory per Node process | **Single-Node VPS Ready**. Add Redis before scaling to >1 Next.js worker/container. |

---

## 3. PostgreSQL Least-Privilege Roles (Self-Hosted & Neon)

Do **not** run the production Next.js server as a superuser or table owner. Separate roles:

```sql
-- 1. Migration & Schema Owner Role (used ONLY during CI/CD or manual migrations)
CREATE ROLE geters_migrator WITH LOGIN PASSWORD '<STRONG_MIGRATOR_PASSWORD>';

-- 2. Application Runtime Role (used by Next.js DATABASE_URL & DIRECT_DATABASE_URL)
CREATE ROLE geters_app WITH LOGIN PASSWORD '<STRONG_APP_PASSWORD>';
ALTER ROLE geters_app SET statement_timeout = '15s';
ALTER ROLE geters_app SET idle_in_transaction_session_timeout = '10s';
ALTER ROLE geters_app SET lock_timeout = '5s';

-- Grant least-privilege runtime DML permissions (no DDL, no DROP/TRUNCATE)
GRANT USAGE ON SCHEMA public TO geters_app;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO geters_app;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO geters_app;
ALTER DEFAULT PRIVILEGES FOR ROLE geters_migrator IN SCHEMA public
  GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO geters_app;
ALTER DEFAULT PRIVILEGES FOR ROLE geters_migrator IN SCHEMA public
  GRANT USAGE, SELECT ON SEQUENCES TO geters_app;

-- 3. Read-Only Reporting / BI Role
CREATE ROLE geters_readonly WITH LOGIN PASSWORD '<STRONG_RO_PASSWORD>';
GRANT USAGE ON SCHEMA public TO geters_readonly;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO geters_readonly;
```

---

## 4. Safe Neon-to-Self-Hosted PostgreSQL Migration Playbook

> **CRITICAL RULE:** Do NOT initialize a fresh self-hosted database from `web/server/db/schema.sql` alone (it is missing 9 tables added by subsequent `.mjs` migrations). Always dump the live schema + data from Neon's **direct** endpoint.

### Step 1: Pre-Migration Audit & Target Provisioning
1. Provision Ubuntu 24.04 LTS VPS with PostgreSQL 16 (and `postgresql-16-contrib` / `pg_trgm`).
2. Verify Neon PostgreSQL major version (`SELECT version();`) matches or is <= target PostgreSQL version.
3. Run additive security & performance migration on source (or target after restore):
   ```bash
   node web/server/db/migrate-security-perf.mjs --dry-run
   # After operator review:
   DIRECT_DATABASE_URL="<DIRECT_POSTGRES_URL>" node web/server/db/migrate-security-perf.mjs
   ```

### Step 2: Backup & Restore (Planned Low-Downtime Maintenance Window)
1. Enable maintenance mode (or pause writes) briefly to guarantee zero write divergence.
2. Export custom-format compressed dump from Neon **direct** endpoint:
   ```bash
   pg_dump "$NEON_DIRECT_URL" \
     --format=custom \
     --no-owner \
     --no-acl \
     --verbose \
     --file=geters_prod_$(date +%F_%H%M).dump
   ```
3. Restore into self-hosted PostgreSQL:
   ```bash
   pg_restore \
     --dbname="$VPS_MIGRATOR_URL" \
     --no-owner \
     --no-acl \
     --exit-on-error \
     --jobs=4 \
     geters_prod_*.dump
   ```
4. Grant `geters_app` runtime permissions and run `ANALYZE;` on all tables.

### Step 3: Integrity & Smoke Verification
1. Compare row counts across all critical tables (`users`, `posts`, `comments`, `messages`, `community_messages`, `user_subscriptions`, `payment_transactions`, `tags`, `media`, `device_tokens`).
2. Verify all indexes (`\di+`) and constraints (`SELECT conname, convalidated FROM pg_constraint WHERE NOT convalidated;`).
3. Update `DATABASE_URL` and `DIRECT_DATABASE_URL` on staging/VPS and verify `GET /api/health` returns `200 { db: "ok" }`.
4. Verify Flutter mobile login (`/api/auth/google/verify`), feed (`/api/posts`), shorts (`/api/shorts`), SSE (`/api/messages/stream`, `/api/community/stream`), and upload (`/api/upload`).

### Step 4: Rollback Plan
- Keep Neon operational (read-only/standby) during the post-cutover verification window.
- If any anomaly occurs, revert `DATABASE_URL` + `DIRECT_DATABASE_URL` to Neon and restart the Next.js service (`systemctl restart geters-web` or `docker compose up -d`).

---

## 5. VPS Hardening & SRE Checklist

1. **OS & SSH:** Dedicated non-root user (`geters`), SSH key-only auth (`PasswordAuthentication no`, `PermitRootLogin no`), `unattended-upgrades` enabled.
2. **Firewall (UFW):** Allow ONLY `22/tcp` (SSH, ideally IP-restricted), `80/tcp`, `443/tcp`. Block `3000/tcp` and `5432/tcp` from public internet (`bind 127.0.0.1`).
3. **Nginx:** Use `deploy/nginx/geters.conf` — enforces `client_max_body_size 55m`, overwrites `X-Real-IP` / `X-Forwarded-For` from `$remote_addr`, disables buffering on `*/stream` SSE routes, and exposes `/.well-known/`.
4. **Process Supervision:** `systemd` or `docker-compose.vps.yml` with `stop_grace_period: 20s` (triggers `web/instrumentation.ts` `SIGTERM` graceful drain of SSE streams & `pg.Pool`).
5. **Backups & PITR:** Configure `pgBackRest` or `WAL-G` shipping WAL segments + nightly base backups to encrypted S3/Backblaze B2, and test restores monthly.
6. **Table Retention Jobs (Cron off-peak):**
   - `DELETE FROM post_views WHERE viewed_at < now() - interval '14 days';`
   - `DELETE FROM user_sessions WHERE last_active_at < now() - interval '45 days';`
   - `DELETE FROM notifications WHERE is_read = true AND created_at < now() - interval '90 days';`
   - `DELETE FROM bot_activities WHERE created_at < now() - interval '90 days';`
