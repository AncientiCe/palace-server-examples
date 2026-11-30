#!/bin/sh
# Install Palace Server as a systemd service with Caddy (HTTPS) and a local
# PostgreSQL with pgvector. For Debian 13 or Ubuntu 24.04 and later. Run as
# root:
#
#   PALACE_DOMAIN=palace.yourco.com PALACE_LICENSE_KEY='...' sh install.sh
#
# Optional:
#   PALACE_VERSION   Palace Server version (default below)
#   PALACE_TARBALL   path to a release tarball you already downloaded
#   DATABASE_URL     use an existing Postgres instead of installing one
#                    (run kubernetes/db-setup.sql there first)
set -eu

PALACE_VERSION="${PALACE_VERSION:-0.8.2}"
: "${PALACE_DOMAIN:?set PALACE_DOMAIN}"
: "${PALACE_LICENSE_KEY:?set PALACE_LICENSE_KEY}"
[ "$(id -u)" -eq 0 ] || { echo "run as root"; exit 1; }

here="$(cd "$(dirname "$0")" && pwd)"
dist="https://github.com/AncientiCe/public-server-dist/releases/download/v${PALACE_VERSION}"

# Same embedding model and pin as the official Docker image.
model_base="https://huggingface.co/Qdrant/all-MiniLM-L6-v2-onnx/resolve/5f1b8cd78bc4fb444dd171e59b18f3a3af89a079"
model_sha="bbd7b466f6d58e646fdc2bd5fd67b2f5e93c0b687011bd4548c420f7bd46f0c5"
vocab_sha="07eced375cec144d27c900241f3e339478dec958f92fddbc551f295c992038a3"

say() { printf '\n==> %s\n' "$*"; }

say "Installing packages"
export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -y -q ca-certificates curl openssl caddy
if [ -z "${DATABASE_URL:-}" ]; then
  apt-get install -y -q postgresql
  pg_major="$(find /usr/lib/postgresql -mindepth 1 -maxdepth 1 -printf '%f\n' | sort -n | tail -1)"
  apt-get install -y -q "postgresql-${pg_major}-pgvector"
fi

say "Creating the palace user"
id palace >/dev/null 2>&1 || useradd --system --no-create-home --home-dir /nonexistent --shell /usr/sbin/nologin palace

say "Installing palace-server ${PALACE_VERSION}"
case "$(uname -m)" in
  x86_64|amd64) arch=x86_64 ;;
  aarch64|arm64) arch=aarch64 ;;
  *) echo "unsupported architecture: $(uname -m)"; exit 1 ;;
esac
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
if [ -n "${PALACE_TARBALL:-}" ]; then
  cp "$PALACE_TARBALL" "$tmp/palace.tar.gz"
else
  asset="palace-server-v${PALACE_VERSION}-linux-${arch}.tar.gz"
  curl -fsSL "$dist/$asset" -o "$tmp/$asset"
  curl -fsSL "$dist/$asset.sha256" -o "$tmp/$asset.sha256"
  (cd "$tmp" && sha256sum -c "$asset.sha256")
  mv "$tmp/$asset" "$tmp/palace.tar.gz"
fi
tar -xzf "$tmp/palace.tar.gz" -C "$tmp" palace-server
install -m 0755 "$tmp/palace-server" /usr/local/bin/palace-server

say "Installing the embedding model"
install -d -m 0755 /opt/palace/model
curl -fsSL "$model_base/model.onnx" -o /opt/palace/model/model.onnx
curl -fsSL "$model_base/vocab.txt" -o /opt/palace/model/vocab.txt
printf '%s  model.onnx\n%s  vocab.txt\n' "$model_sha" "$vocab_sha" > "$tmp/model.sha256"
(cd /opt/palace/model && sha256sum -c "$tmp/model.sha256")
chmod 0644 /opt/palace/model/*

if [ -z "${DATABASE_URL:-}" ]; then
  say "Setting up PostgreSQL"
  systemctl enable --now postgresql
  app_pw="$(openssl rand -hex 24)"
  runuser -u postgres -- psql -q -v ON_ERROR_STOP=1 <<'SQL'
SELECT 'CREATE DATABASE palace' WHERE NOT EXISTS (SELECT 1 FROM pg_database WHERE datname = 'palace')\gexec
SQL
  runuser -u postgres -- psql -q -d palace -v ON_ERROR_STOP=1 -v app_password="$app_pw" <<'SQL'
CREATE EXTENSION IF NOT EXISTS vector;
CREATE EXTENSION IF NOT EXISTS pgcrypto;
SELECT 'CREATE ROLE palace_app LOGIN NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE NOREPLICATION'
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'palace_app')\gexec
ALTER ROLE palace_app PASSWORD :'app_password';
GRANT CONNECT, TEMPORARY ON DATABASE palace TO palace_app;
GRANT USAGE, CREATE ON SCHEMA public TO palace_app;
SQL
  DATABASE_URL="postgres://palace_app:${app_pw}@127.0.0.1:5432/palace"
fi

say "Writing /etc/palace/palace.env"
install -d -m 0750 -g palace /etc/palace
umask 027
cat > /etc/palace/palace.env <<EOF
DATABASE_URL=${DATABASE_URL}
PALACE_LICENSE_KEY=${PALACE_LICENSE_KEY}
PALACE_JWT_SECRET=$(openssl rand -hex 32)
PALACE_BOOTSTRAP_TOKEN=$(openssl rand -hex 24)
PALACE_PUBLIC_URL=https://${PALACE_DOMAIN}
PALACE_SERVER_BIND=127.0.0.1:8080
PALACE_EMBED_MODEL_DIR=/opt/palace/model
PALACE_DB_MAX_CONNECTIONS=10
EOF
if [ -n "${PALACE_LICENSE_API_URL:-}" ]; then
  echo "PALACE_LICENSE_API_URL=${PALACE_LICENSE_API_URL}" >> /etc/palace/palace.env
fi
chown root:palace /etc/palace/palace.env
chmod 0640 /etc/palace/palace.env
umask 022

say "Installing the service, Caddy config and bootstrap helper"
install -m 0644 "$here/palace-server.service" /etc/systemd/system/palace-server.service
sed "s/{\$PALACE_DOMAIN}/${PALACE_DOMAIN}/" "$here/Caddyfile" > /etc/caddy/Caddyfile
install -m 0700 "$here/bootstrap.sh" /usr/local/sbin/palace-bootstrap
systemctl daemon-reload
systemctl enable --now palace-server
systemctl restart caddy

say "Done"
echo "Check:  systemctl status palace-server   and   journalctl -u palace-server"
echo "Then create the first admin:  palace-bootstrap 'Your Co' yourco you@yourco.com"
