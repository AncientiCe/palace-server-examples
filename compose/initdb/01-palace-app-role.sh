#!/bin/sh
# Runs ONCE, as the Postgres superuser, when the data volume is first
# initialised (docker-entrypoint-initdb.d). It is NOT re-run on existing
# volumes. See "Upgrading from a kit without palace_app" in README.md.
#
# Creates the least-privilege role palace-server connects as. palace_app is
# NOT a superuser and has NOBYPASSRLS, so row-level security (tenant
# isolation) is enforced on every query, including on tables it owns
# (the migrations use FORCE ROW LEVEL SECURITY).
set -eu

: "${PALACE_DB_APP_PASSWORD:?PALACE_DB_APP_PASSWORD must be set}"

psql -v ON_ERROR_STOP=1 \
     --username "$POSTGRES_USER" \
     --dbname "$POSTGRES_DB" \
     -v app_password="$PALACE_DB_APP_PASSWORD" \
     -v db_name="$POSTGRES_DB" <<'EOSQL'
-- `vector` is not a trusted extension, so only a superuser can create it.
-- The migrations' `CREATE EXTENSION IF NOT EXISTS` then become no-ops.
CREATE EXTENSION IF NOT EXISTS vector;
CREATE EXTENSION IF NOT EXISTS pgcrypto;

CREATE ROLE palace_app LOGIN
    NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE NOREPLICATION
    PASSWORD :'app_password';

GRANT CONNECT, TEMPORARY ON DATABASE :"db_name" TO palace_app;
-- PG15+ no longer lets every role create objects in `public`; palace_app
-- runs the schema migrations on startup, so it needs CREATE there.
GRANT USAGE, CREATE ON SCHEMA public TO palace_app;
EOSQL
