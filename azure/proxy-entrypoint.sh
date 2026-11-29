#!/bin/sh
# Starts the ingress proxy sidecar (nginxinc/nginx-unprivileged). Container
# Apps has no config files or config maps, so Terraform passes
# proxy.conf.template in PROXY_CONF_TEMPLATE. This writes it where the
# image's envsubst step picks it up, then hands over to the image's own
# entrypoint.
#
# BOOTSTRAP_TOKEN comes from Key Vault while enable_bootstrap is true and is
# unset otherwise; an empty token turns /bootstrap off in the proxy.
set -eu

: "${PROXY_CONF_TEMPLATE:?PROXY_CONF_TEMPLATE must be set}"

export BOOTSTRAP_TOKEN="${BOOTSTRAP_TOKEN:-}"
export NGINX_ENVSUBST_TEMPLATE_DIR=/tmp/nginx-templates
export NGINX_ENVSUBST_FILTER='^BOOTSTRAP_TOKEN$'

mkdir -p "$NGINX_ENVSUBST_TEMPLATE_DIR"
# Replaces the image's default.conf, which would listen on 8080 (Palace's port).
printf '%s\n' "$PROXY_CONF_TEMPLATE" >"$NGINX_ENVSUBST_TEMPLATE_DIR/default.conf.template"

exec /docker-entrypoint.sh nginx -g 'daemon off;'
