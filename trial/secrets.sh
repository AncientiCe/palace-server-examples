#!/bin/sh
# Generates the trial's secrets once. Runs in the `secrets` container.
set -eu

[ ! -f /secrets/palace.env ] || exit 0

random() { od -An -N32 -tx1 /dev/urandom | tr -d ' \n'; }

app_password=$(random)
cat > /secrets/postgres.env <<ENV
POSTGRES_PASSWORD=$(random)
PALACE_DB_APP_PASSWORD=$app_password
ENV
# Written last: its presence marks the set as complete.
cat > /secrets/palace.env.tmp <<ENV
DATABASE_URL=postgres://palace_app:$app_password@postgres:5432/palace
PALACE_JWT_SECRET=$(random)
PALACE_BOOTSTRAP_TOKEN=$(random)
ENV
mv /secrets/palace.env.tmp /secrets/palace.env
