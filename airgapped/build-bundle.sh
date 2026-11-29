#!/bin/sh
# Build an offline bundle on a machine WITH internet access.
#
#   ./build-bundle.sh 0.8.1
#
# Produces palace-airgapped-<version>.tar.gz (+ .sha256) holding the three
# container images and the Compose setup. Copy both files to the offline
# machine and follow README.md there.
set -eu

version="${1:?usage: $0 <palace-version>   for example: $0 0.8.1}"
here="$(cd "$(dirname "$0")" && pwd)"
out="palace-airgapped-${version}"
images="ghcr.io/ancientice/palace-server:${version} pgvector/pgvector:pg18 caddy:2"

rm -rf "$out" && mkdir -p "$out/certs"

for image in $images; do
  docker image inspect "$image" >/dev/null 2>&1 || docker pull "$image"
done
echo "Saving images..."
# shellcheck disable=SC2086 # word splitting of $images is intended
docker save $images | gzip > "$out/images.tar.gz"

cp "$here/../compose/docker-compose.yml" "$out/"
cp -r "$here/../compose/initdb" "$out/"
cp "$here/docker-compose.airgapped.yml" "$here/Caddyfile.airgapped" "$out/"
sed "s/^PALACE_VERSION=.*/PALACE_VERSION=${version}/" "$here/../compose/.env.example" > "$out/.env.example"
cp "$here/README.md" "$out/"

tar -czf "$out.tar.gz" "$out"
sha256sum "$out.tar.gz" > "$out.tar.gz.sha256"
rm -rf "$out"
echo "Done: $out.tar.gz ($(du -h "$out.tar.gz" | cut -f1))"
