#!/usr/bin/env bash
# ClipHarbour Studio Own-Server — build recipe for the custom Caddy binary (with the replace-response plugin).
# The kit ships the exact prod binary (caddy-custom/caddy). Use this recipe only to rebuild it from source.
#
# Pinned inputs (read from the prod binary with `caddy build-info`, 31.12.2026; tags re-checked upstream 31.12.2026:
#   caddy v2.11.9 = latest GitHub release; replace-response pseudo-version = commit 80962887e4c6 of 18.06.2025;
#   caddy:2.11.9-builder exists on Docker Hub, index digest pinned below):
#   caddy                     v2.11.9
#   replace-response plugin   v0.0.0-20250618171559-80962887e4c6
#   Go                        go1.27.3, linux/amd64, CGO_ENABLED=0, -trimpath, tags nobadger,nomysql,nopgx
#   builder image             caddy:2.11.9-builder@sha256:409a9e51… (xcaddy; its own Go toolchain — the Go patch version
#                             of the rebuild is printed below and may differ from the prod binary's go1.27.3)
# Architecture: x86_64 (amd64) servers only. ARM64 (e.g. Hetzner CAX) is not supported by this kit.
#
# Usage: ./build_caddy.sh            -> writes ./caddy.rebuilt and compares its sha256 with the shipped binary
# Needs Docker and internet access. Does not touch the running Caddy.
set -euo pipefail
cd "$(dirname "$0")"
case "$(uname -m)" in x86_64|amd64) ;; *) echo "ERROR: needs an x86_64 (amd64) host" >&2; exit 1;; esac

CADDY_VERSION="v2.11.9"
PLUGIN="github.com/caddyserver/replace-response@v0.0.0-20250618171559-80962887e4c6"
BUILDER_IMAGE="caddy:2.11.9-builder@sha256:409a9e515de42fb07fda78ac23b0c37f75d6a039858c399cad3de5c1c97eeeeb"
SHIPPED_SHA256="28a3603fd29792e4cd15e410889c4ab2e2be777c12e23e05d703b174bb44012c"

OUT="$PWD/build-out"
mkdir -p "${OUT}"
docker run --rm --platform linux/amd64 -v "${OUT}:/out" -e GOARCH=amd64 -e GOOS=linux -e CGO_ENABLED=0 \
  "${BUILDER_IMAGE}" xcaddy build "${CADDY_VERSION}" --with "${PLUGIN}" --output /out/caddy.rebuilt
mv "${OUT}/caddy.rebuilt" ./caddy.rebuilt
rmdir "${OUT}"
chmod 755 ./caddy.rebuilt

echo "shipped : ${SHIPPED_SHA256}"
echo "rebuilt : $(sha256sum ./caddy.rebuilt | cut -d' ' -f1)"
./caddy.rebuilt version
./caddy.rebuilt build-info | grep -E '^(go|path|mod|dep +github.com/caddyserver/replace-response)' | head -5
./caddy.rebuilt list-modules | grep -E 'replace' || { echo "ERROR: replace module missing" >&2; exit 1; }
if [ "$(sha256sum ./caddy.rebuilt | cut -d' ' -f1)" = "${SHIPPED_SHA256}" ]; then
  echo "OK: rebuilt binary is byte-identical to the shipped prod binary"
else
  echo "NOTE: checksum differs (a different Go patch version changes the bytes). Check 'version' = v2.11.9 and that"
  echo "      http.handlers.replace_response is listed; the shipped binary stays the reference for prod parity."
fi
