#!/usr/bin/env bash
# ClipHarbour Studio Own-Server — backup script (handover pack v2, 31.12.2026)
#
# Produces the SAME archive layout as the ClipHarbour production server, so RESTORE_RUNBOOK.md
# and restore_clipharbour.sh work for both:
#   clipharbour_YYYYMMDD_HHMMSS.tar
#     YYYYMMDD_HHMMSS/postgres_all.sql.gz.enc    pg_dumpall (studio + temporal + temporal_visibility)
#     YYYYMMDD_HHMMSS/postiz_config.tar.gz.enc   Postiz /config + /uploads volumes, .env, docker-compose.yml,
#                                                Caddyfile (+ Caddyfile.domain if the IP trial file is active),
#                                                Dockerfile.clipharbour, brand/, overrides/, site/, caddy-custom/,
#                                                caddy-mcp/, postgres-init/, dynamicconfig/, channel_registry.json
# Kit v3.1: caddy-mcp/ (MCP blocked/enabled snippets) is included, so a restore needs no kit copy for it.
#   clipharbour_YYYYMMDD_HHMMSS.tar.sha256
# Redis is not saved (same as production): it holds only the job queue and starts empty.
# Every part is AES-256 encrypted (openssl, PBKDF2, 200000 iterations) with the key file. Without a key the
# script refuses to run, unless ALLOW_UNENCRYPTED=1 is set (then files have no .enc suffix).
#
# Install:
#   sudo install -m 700 backup_clipharbour.sh /usr/local/bin/backup_clipharbour.sh
#   openssl rand -base64 48 | sudo tee /root/.clipharbour_backup_key >/dev/null && sudo chmod 600 /root/.clipharbour_backup_key
#   (keep a copy of the key OFF the server — without it encrypted backups cannot be opened)
# Daily at 03:15:
#   echo '15 3 * * * /usr/local/bin/backup_clipharbour.sh >> /var/log/clipharbour-backup.log 2>&1' | sudo tee /etc/cron.d/clipharbour-backup
# Restore: see RESTORE_RUNBOOK.md
set -euo pipefail
umask 077

STACK_DIR="${STACK_DIR:-/opt/clipharbour}"
PG_CONTAINER="${PG_CONTAINER:-postiz-postgres}"
APP_CONTAINER="${APP_CONTAINER:-postiz}"
BACKUP_DIR="${BACKUP_DIR:-/var/backups/clipharbour}"
BACKUP_KEY_FILE="${BACKUP_KEY_FILE:-/root/.clipharbour_backup_key}"
RETENTION_DAYS="${RETENTION_DAYS:-14}"
ALLOW_UNENCRYPTED="${ALLOW_UNENCRYPTED:-0}"

log()  { echo "[$(date '+%F %T %Z')] $*"; }
fail() { echo "[$(date '+%F %T %Z')] ERROR: $*" >&2; exit 1; }
trap 'echo "[$(date "+%F %T %Z")] ERROR: backup aborted at line $LINENO" >&2' ERR

[ "$(id -u)" -eq 0 ] || fail "please run as root (sudo)"
command -v docker >/dev/null 2>&1 || fail "docker not found"

if [ -f "${STACK_DIR}/.env" ]; then
  set -a; . "${STACK_DIR}/.env"; set +a
fi
PG_USER="${POSTGRES_USER:-postiz}"

docker inspect -f '{{.State.Running}}' "${PG_CONTAINER}" 2>/dev/null | grep -q true || fail "container ${PG_CONTAINER} is not running"

ENCRYPT=0
if [ -s "${BACKUP_KEY_FILE}" ]; then
  ENCRYPT=1
elif [ "${ALLOW_UNENCRYPTED}" != "1" ]; then
  fail "no backup key at ${BACKUP_KEY_FILE}; refusing to write an unencrypted backup (set ALLOW_UNENCRYPTED=1 to override)"
fi

TS="$(date -u +%Y%m%d_%H%M%S)"
mkdir -p "${BACKUP_DIR}"
WORK="${BACKUP_DIR}/.work_${TS}"
OUT="${WORK}/${TS}"
mkdir -p "${OUT}"
cleanup() { rm -rf "${WORK}"; }
trap cleanup EXIT

# stdin -> file (encrypted if a key exists)
save() {
  local out="$1"
  if [ "${ENCRYPT}" -eq 1 ]; then
    openssl enc -aes-256-cbc -salt -pbkdf2 -iter 200000 -pass "file:${BACKUP_KEY_FILE}" -out "${out}.enc"
  else
    cat > "${out}"
  fi
}

mount_src() {  # container destination -> host path of that mount
  docker inspect "$1" -f "{{range .Mounts}}{{if or (eq .Destination \"$2\") (eq .Destination \"$2/\")}}{{.Source}}{{end}}{{end}}" 2>/dev/null || true
}

log "[1/4] PostgreSQL dump (all databases)..."
docker exec "${PG_CONTAINER}" pg_dumpall -U "${PG_USER}" --clean --if-exists | gzip -9 | save "${OUT}/postgres_all.sql.gz"

log "[2/4] Postiz /config + /uploads volumes, settings and deployment files..."
TAR_LIST=()
CFG_VOL="$(mount_src "${APP_CONTAINER}" /config)"
UP_VOL="$(mount_src "${APP_CONTAINER}" /uploads)"
[ -n "${CFG_VOL}" ] && [ -d "${CFG_VOL}" ] && TAR_LIST+=("${CFG_VOL}")
if [ "${STORAGE_PROVIDER:-local}" = "local" ] && [ -n "${UP_VOL}" ] && [ -d "${UP_VOL}" ]; then
  TAR_LIST+=("${UP_VOL}")
fi
for f in .env docker-compose.yml Caddyfile Caddyfile.domain Caddyfile.ip-http channel_registry.json studio_queue.json Dockerfile.clipharbour brand overrides site caddy-custom caddy-mcp postgres-init dynamicconfig; do
  [ -e "${STACK_DIR}/${f}" ] && TAR_LIST+=("${STACK_DIR}/${f}")
done
[ "${#TAR_LIST[@]}" -gt 0 ] || fail "nothing to back up in ${STACK_DIR}"
tar -czf - "${TAR_LIST[@]}" | save "${OUT}/postiz_config.tar.gz"

log "[3/4] Pack and verify..."
ARCHIVE="${BACKUP_DIR}/clipharbour_${TS}.tar"
tar -cf "${ARCHIVE}" -C "${WORK}" "${TS}"
SIZE="$(stat -c%s "${ARCHIVE}")"
[ "${SIZE}" -ge 1024 ] || { rm -f "${ARCHIVE}"; fail "archive suspiciously small (${SIZE} bytes)"; }
tar -tf "${ARCHIVE}" >/dev/null || fail "archive cannot be read back"
( cd "${BACKUP_DIR}" && sha256sum "clipharbour_${TS}.tar" > "clipharbour_${TS}.tar.sha256" )
if [ "${ENCRYPT}" -eq 1 ]; then
  openssl enc -d -aes-256-cbc -pbkdf2 -iter 200000 -pass "file:${BACKUP_KEY_FILE}" -in "${OUT}/postgres_all.sql.gz.enc" | gunzip -t || fail "encrypted database dump failed verification"
  openssl enc -d -aes-256-cbc -pbkdf2 -iter 200000 -pass "file:${BACKUP_KEY_FILE}" -in "${OUT}/postiz_config.tar.gz.enc" | tar -tz >/dev/null || fail "encrypted config archive failed verification"
fi

log "[4/4] Remove backups older than ${RETENTION_DAYS} days..."
find "${BACKUP_DIR}" -maxdepth 1 -name 'clipharbour_*.tar' -mtime +"${RETENTION_DAYS}" -print -delete | sed 's/^/  removed /' || true
find "${BACKUP_DIR}" -maxdepth 1 -name 'clipharbour_*.tar.sha256' -mtime +"${RETENTION_DAYS}" -delete || true

if [ "${ENCRYPT}" -eq 1 ]; then ENC_TXT="encrypted"; else ENC_TXT="NOT encrypted (ALLOW_UNENCRYPTED=1)"; fi
log "OK: ${ARCHIVE} (${SIZE} bytes, ${ENC_TXT})"
