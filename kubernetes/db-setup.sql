-- Run once against your managed Postgres as its admin user (for example
-- doadmin, postgres, or the RDS master user), connected to the `palace`
-- database:
--
--   psql "postgres://ADMIN:PASSWORD@HOST:5432/palace?sslmode=require" \
--     -v app_password="$(openssl rand -hex 24)" -f db-setup.sql
--
-- Keep the password you pass: it goes into the database-url secret.

-- `vector` is not a trusted extension, so the admin creates it.
CREATE EXTENSION IF NOT EXISTS vector;
CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- The role Palace Server connects as. It cannot bypass row-level security,
-- so tenant isolation is enforced on every query.
CREATE ROLE palace_app LOGIN
    NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE NOREPLICATION
    PASSWORD :'app_password';

GRANT CONNECT, TEMPORARY ON DATABASE palace TO palace_app;
-- Palace runs its own migrations at startup, so it creates tables here.
GRANT USAGE, CREATE ON SCHEMA public TO palace_app;
