#!/bin/sh
# Create the first organization and admin, then turn bootstrap off.
#   palace-bootstrap 'Your Co' yourco you@yourco.com
set -eu
[ "$#" -eq 3 ] || { echo "usage: $0 'Org Name' org-slug admin@example.com"; exit 2; }

token="$(sed -n 's/^PALACE_BOOTSTRAP_TOKEN=//p' /etc/palace/palace.env)"
[ -n "$token" ] || { echo "bootstrap is already off"; exit 1; }

body=$(printf '{"org_name":"%s","org_slug":"%s","admin_email":"%s"}' "$1" "$2" "$3")
resp=$(curl -s -X POST http://127.0.0.1:8080/bootstrap \
  -H "X-Bootstrap-Token: $token" -H "Content-Type: application/json" -d "$body")
echo "$resp"

case "$resp" in
  *'"api_key"'*)
    sed -i '/^PALACE_BOOTSTRAP_TOKEN=/d' /etc/palace/palace.env
    systemctl restart palace-server
    echo "Save api_key and org_id above. Bootstrap is now off."
    ;;
  *)
    echo "Bootstrap did not succeed; it is still on."
    exit 1
    ;;
esac
