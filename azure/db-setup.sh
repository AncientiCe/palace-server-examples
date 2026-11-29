#!/bin/sh
# Prepares the Palace database. Runs as the Flexible Server administrator,
# inside the manually started Container Apps job from database.tf (Terraform
# passes this file as its command). Safe to run again: every step is skipped
# if it is already done.
#
# Connection comes from the standard libpq variables: PGHOST, PGPORT,
# PGDATABASE, PGUSER, PGPASSWORD, PGSSLMODE, PGSSLROOTCERT.
# APP_DB_PASSWORD is the password for the palace_app role.
#
# On Azure the administrator is a member of azure_pg_admin, not a superuser.
# That is enough here: it may create the extensions listed in the
# azure.extensions server parameter, and it has CREATEROLE. A new role
# without BYPASSRLS needs no superuser.
set -eu

: "${APP_DB_PASSWORD:?APP_DB_PASSWORD must be set}"

i=0
until psql -c 'select 1' >/dev/null 2>&1; do
  i=$((i + 1))
  if [ "$i" -gt 30 ]; then
    echo "database not reachable" >&2
    psql -c 'select 1'
    exit 1
  fi
  sleep 10
done

psql -v ON_ERROR_STOP=1 -v app_password="$APP_DB_PASSWORD" <<'SQL'
-- `vector` is not a trusted extension, so the admin creates it.
CREATE EXTENSION IF NOT EXISTS vector;
CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- The role Palace Server connects as. It cannot bypass row-level security,
-- so tenant isolation is enforced on every query.
SELECT 'CREATE ROLE palace_app LOGIN NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE NOREPLICATION PASSWORD ' || quote_literal(:'app_password')
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'palace_app')\gexec

GRANT CONNECT, TEMPORARY ON DATABASE palace TO palace_app;
-- Palace runs its own migrations at startup, so it creates tables here.
GRANT USAGE, CREATE ON SCHEMA public TO palace_app;

SELECT rolname, rolsuper, rolbypassrls FROM pg_roles WHERE rolname = 'palace_app';
SELECT extname, extversion FROM pg_extension WHERE extname IN ('vector', 'pgcrypto') ORDER BY extname;
SQL

echo "Database ready for Palace."
