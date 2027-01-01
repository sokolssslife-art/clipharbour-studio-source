#!/usr/bin/env bash
# ClipHarbour Studio Own-Server — restore script (kit v3, 31.12.2026)
# Restores a backup made by the production server or by backup_clipharbour.sh:
#   clipharbour_YYYYMMDD_HHMMSS.tar -> YYYYMMDD_HHMMSS/postgres_all.sql.gz[.enc]
#                                                     postiz_config.tar.gz[.enc]
# postiz_config.tar.gz holds RELATIVE paths: opt/clipharbour/... and
#   var/lib/docker/volumes/<project>_postiz-config/_data/... and .../<project>_postiz-uploads/_data/...
# Kit v3: nothing is ever extracted into /. The archive is unpacked into a private temp folder (mktemp -d, chmod 700);
# settings are copied into STACK_DIR and volume data into the named volumes clipharbour_postiz-{config,uploads}
# through a throw-away container (docker run --rm -v clipharbour_<vol>:/dst ...). The compose project name must be
# pinned (name: clipharbour). PostgreSQL is restored into freshly dropped databases with psql -v ON_ERROR_STOP=1;
# the restore stops on the first SQL error. Redis is not in the backup (queue only) and starts empty.
#
# Usage:
#   sudo ./restore_clipharbour.sh --dry-run BACKUP.tar [--key KEYFILE] [--kit-stack DIR]
#   sudo ./restore_clipharbour.sh           BACKUP.tar [--key KEYFILE] [--kit-stack DIR] [--ip-trial [--trial-port 8080]]
#
# --dry-run     checks, decrypts and inspects everything in a private temp folder and prints the plan.
#               It does not write to STACK_DIR or Docker volumes and does not start or stop containers.
# --kit-stack DIR  the stack/ folder of this kit. Its docker-compose.yml replaces an older restored one (saved as
#               docker-compose.yml.restored), and it fills in files a backup does not contain (site/, caddy-custom/ ...).
# --ip-trial    after restoring, switch to the SSH-tunnel trial: Caddyfile.ip-http becomes Caddyfile, Caddy is published
#               ONLY on 127.0.0.1:<trial-port>, and .env APP_DOMAIN / MAIN_URL / FRONTEND_URL / NEXT_PUBLIC_BACKEND_URL
#               are rewritten to http://127.0.0.1:<trial-port>, and RUN_CRON=false is set (kit v3.1: the copy never publishes
#               scheduled posts and never rotates channel tokens). Open it with: ssh -L 8080:127.0.0.1:8080 root@<server>
# Default key: /root/.clipharbour_backup_key. The key is never printed.
# Supported servers: x86_64 (amd64) only.
set -euo pipefail
umask 077

DRY=0; ARCHIVE=""; KEY="/root/.clipharbour_backup_key"; KIT=""; IPTRIAL=0; TPORT=8080
STACK_DIR="${STACK_DIR:-/opt/clipharbour}"
PROJECT="clipharbour"
PG_CONTAINER="postiz-postgres"
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY=1 ;;
    --key) KEY="$2"; shift ;;
    --kit-stack) KIT="$(readlink -f "$2")"; shift ;;
    --ip-trial) IPTRIAL=1 ;;
    --trial-port) TPORT="$2"; shift ;;
    -h|--help) sed -n '2,28p' "$0"; exit 0 ;;
    -*) echo "unknown option: $1" >&2; exit 2 ;;
    *) ARCHIVE="$1" ;;
  esac
  shift
done

log()  { echo "[$(date '+%F %T %Z')] $*"; }
fail() { echo "[$(date '+%F %T %Z')] ERROR: $*" >&2; exit 1; }
[ -n "${ARCHIVE}" ] || fail "usage: $0 [--dry-run] BACKUP.tar [--key KEYFILE] [--kit-stack DIR] [--ip-trial]"
[ -f "${ARCHIVE}" ] || fail "backup not found: ${ARCHIVE}"
[[ "${TPORT}" =~ ^[0-9]{2,5}$ ]] || fail "--trial-port must be a number"
ARCHIVE="$(readlink -f "${ARCHIVE}")"
if [ "${DRY}" -eq 0 ] && [ "$(id -u)" -ne 0 ]; then fail "please run as root (sudo)"; fi
case "$(uname -m)" in x86_64|amd64) ;; *) fail "unsupported CPU architecture $(uname -m): ClipHarbour Own-Server needs x86_64 (amd64)";; esac
if [ "${IPTRIAL}" -eq 1 ]; then [ -n "${KIT}" ] && [ -f "${KIT}/Caddyfile.ip-http" ] || fail "--ip-trial needs --kit-stack with Caddyfile.ip-http"; fi

TMP="$(mktemp -d "${TMPDIR:-/tmp}/clipharbour-restore.XXXXXX")"
chmod 700 "${TMP}"
cleanup() { rm -rf "${TMP}"; }
trap cleanup EXIT

log "Step 1/9: checksum"
if [ -f "${ARCHIVE}.sha256" ]; then
  # compare hashes only: the .sha256 file records the path of the server that made the backup
  EXPECT="$(awk 'NR==1{print $1}' "${ARCHIVE}.sha256")"
  ACTUAL="$(sha256sum "${ARCHIVE}" | awk '{print $1}')"
  [ -n "${EXPECT}" ] && [ "${EXPECT}" = "${ACTUAL}" ] || fail "checksum mismatch"
  log "  sha256 OK"
else
  log "  no .sha256 file next to the archive; skipping checksum"
fi

log "Step 2/9: unpack outer archive"
tar -xf "${ARCHIVE}" -C "${TMP}"
INNER="$(find "${TMP}" -mindepth 1 -maxdepth 1 -type d | head -n1)"
[ -n "${INNER}" ] || fail "archive has no timestamp folder inside"
ls -la "${INNER}" | sed 's/^/  /'

decrypt() {  # base name without suffix -> writes ${INNER}/<base>
  local base="$1"
  if [ -f "${INNER}/${base}.enc" ]; then
    [ -s "${KEY}" ] || fail "encrypted backup but key file not found: ${KEY}"
    openssl enc -d -aes-256-cbc -pbkdf2 -iter 200000 -pass "file:${KEY}" -in "${INNER}/${base}.enc" -out "${INNER}/${base}" \
      || fail "decryption failed for ${base}.enc (wrong key?)"
    log "  decrypted ${base}.enc"
  elif [ -f "${INNER}/${base}" ]; then
    log "  ${base} is not encrypted"
  else
    return 1
  fi
}

log "Step 3/9: decrypt"
decrypt postgres_all.sql.gz || fail "postgres_all.sql.gz(.enc) missing"
CFG=""
if decrypt postiz_config.tar.gz; then
  CFG="${INNER}/postiz_config.tar.gz"
elif decrypt config_and_env.tar.gz; then
  CFG="${INNER}/config_and_env.tar.gz"
  log "  NOTE: old kit v1 layout (config_and_env.tar.gz)"
else
  fail "postiz_config.tar.gz(.enc) missing"
fi
if [ -f "${INNER}/redis_dump.rdb.enc" ] || [ -f "${INNER}/redis_dump.rdb" ]; then
  log "  Redis snapshot present (old kit v1); it is not needed and will be ignored"
else
  log "  no Redis snapshot (normal for production and kit v2 backups); Redis starts empty"
fi

log "Step 4/9: inspect contents"
gunzip -t "${INNER}/postgres_all.sql.gz" || fail "database dump is corrupt"
DBS="$(gunzip -c "${INNER}/postgres_all.sql.gz" | grep -oE '^CREATE DATABASE [a-zA-Z0-9_]+' | awk '{print $3}' | tr '\n' ' ')"
log "  database dump OK; databases: ${DBS}"
tar -tzf "${CFG}" >/dev/null || fail "config archive is corrupt"
LIST="${TMP}/config.list"
tar -tzvf "${CFG}" > "${LIST}"
if tar -tzf "${CFG}" | grep -qE '(^/|(^|/)\.\./)'; then fail "config archive contains absolute or parent paths"; fi
for need in opt/clipharbour/.env opt/clipharbour/docker-compose.yml opt/clipharbour/Caddyfile; do
  if grep -qE " ${need}$" "${LIST}"; then log "  found ${need}"; else log "  MISSING ${need}"; fi
done
UP_PREFIX="$(tar -tzf "${CFG}" | grep -oE '^var/lib/docker/volumes/[^/]+_postiz-uploads/_data/' | head -n1 || true)"
CFG_PREFIX="$(tar -tzf "${CFG}" | grep -oE '^var/lib/docker/volumes/[^/]+_postiz-config/_data/' | head -n1 || true)"
UP_FILES=0
if [ -n "${UP_PREFIX}" ]; then
  UP_FILES="$(awk -v p="${UP_PREFIX}" 'substr($1,1,1) == "-" && index($NF, p) == 1' "${LIST}" | wc -l)"
  log "  uploads volume data: ${UP_FILES} files under ${UP_PREFIX}"
else
  log "  no uploads volume data in this backup"
fi
if [ -n "${CFG_PREFIX}" ]; then log "  config volume data under ${CFG_PREFIX}"; else log "  no config volume data in this backup"; fi
for d in brand overrides Dockerfile.clipharbour site caddy-custom postgres-init dynamicconfig; do
  if grep -qE " opt/clipharbour/${d}(/|$)" "${LIST}"; then S=backup
  elif [ -n "${KIT}" ] && [ -e "${KIT}/${d}" ]; then S="kit stack/"
  else S="MISSING (not in backup, no --kit-stack)"; fi
  log "  ${d}: ${S}"
done


# links: refuse any symlink/hardlink whose target is absolute or climbs out
if awk 'substr($1,1,1)=="l" || substr($1,1,1)=="h"' "${LIST}" | grep -qE -- '-> (/|.*(^|/)\.\.(/|$))|link to (/|.*\.\./)'; then
  fail "config archive contains a link pointing outside the archive"
fi
PG_USER_DUMP="$(gunzip -c "${INNER}/postgres_all.sql.gz" | grep -m1 -oE '^ALTER ROLE [a-zA-Z0-9_"]+ WITH SUPERUSER' | awk '{print $3}' | tr -d '"' || true)"
log "  superuser role in dump: ${PG_USER_DUMP:-unknown}"

if [ "${DRY}" -eq 1 ]; then
  log "Step 5-9: DRY RUN — plan only, nothing is written outside ${TMP}"
  cat <<PLAN
  1. extract ${CFG##*/} into a private temp folder (chmod 700) — never into /
  2. copy opt/clipharbour/* into ${STACK_DIR}; kit stack fills missing files; kit compose replaces an older compose
  3. check 'name: ${PROJECT}' in docker-compose.yml; docker compose down (volumes kept); build the overlay image
  4. docker compose up --no-start; copy volume data into ${PROJECT}_postiz-uploads / ${PROJECT}_postiz-config via docker run --rm
  5. start PostgreSQL only; DROP DATABASE ... WITH (FORCE) for: ${DBS}
  6. psql -v ON_ERROR_STOP=1 (the dump's DROP/CREATE ROLE for the bootstrap superuser are skipped); stop on the first error
  7. docker compose up -d; wait until all containers are healthy; print DB and upload counts
PLAN
  if [ "${IPTRIAL}" -eq 1 ]; then echo "  8. --ip-trial: Caddyfile.ip-http -> Caddyfile; .env URLs -> http://127.0.0.1:${TPORT}; RUN_CRON=false; Caddy on 127.0.0.1:${TPORT} only"; fi
  log "DRY RUN OK"
  exit 0
fi

command -v docker >/dev/null 2>&1 || fail "docker not found"
docker compose version >/dev/null 2>&1 || fail "docker compose plugin not found"

log "Step 5/9: extract settings and volume data into a private temp folder"
EX="${TMP}/extract"; mkdir -m 700 "${EX}"
tar -xzpf "${CFG}" -C "${EX}" --numeric-owner --no-overwrite-dir
mkdir -p "${STACK_DIR}"
if [ -f "${STACK_DIR}/.env" ]; then cp -p "${STACK_DIR}/.env" "${STACK_DIR}/.env.before_restore_$(date +%Y%m%d_%H%M%S)"; fi
if [ -d "${EX}/opt/clipharbour" ]; then
  cp -a "${EX}/opt/clipharbour/." "${STACK_DIR}/"
  log "  settings copied into ${STACK_DIR}"
else
  log "  WARNING: no opt/clipharbour in the backup; using the existing ${STACK_DIR}"
fi
if [ -n "${KIT}" ]; then
  if [ -f "${STACK_DIR}/docker-compose.yml" ] && ! grep -q 'HTTP_PUBLISH' "${STACK_DIR}/docker-compose.yml"; then
    cp -p "${STACK_DIR}/docker-compose.yml" "${STACK_DIR}/docker-compose.yml.restored"
    cp -p "${KIT}/docker-compose.yml" "${STACK_DIR}/docker-compose.yml"
    log "  older compose replaced by the kit v3 compose (restored one kept as docker-compose.yml.restored)"
  fi
  for d in brand overrides Dockerfile.clipharbour site caddy-custom caddy-mcp postgres-init dynamicconfig Caddyfile docker-compose.yml; do
    if [ ! -e "${STACK_DIR}/${d}" ] && [ -e "${KIT}/${d}" ]; then cp -a "${KIT}/${d}" "${STACK_DIR}/${d}"; log "  added ${d} from kit"; fi
  done
  # kit v3 files a v2/prod backup does not have
  [ -f "${STACK_DIR}/brand/clipharbour-source.js" ] || { cp -p "${KIT}/brand/clipharbour-source.js" "${STACK_DIR}/brand/"; log "  added brand/clipharbour-source.js from kit"; }
  # kit v3.1: AGPL source archive served at /source/ — take the kit copy when the backup has none, or when the backup
  # still carries the v3 link script that points to GitHub
  if [ -d "${KIT}/site/source" ]; then
    if [ ! -f "${STACK_DIR}/site/source/clipharbour-studio-source.tar.gz" ] || grep -q 'github.com/sokolssslife-art' "${STACK_DIR}/brand/clipharbour-source.js" 2>/dev/null; then
      mkdir -p "${STACK_DIR}/site/source"; cp -a "${KIT}/site/source/." "${STACK_DIR}/site/source/"; log "  added site/source (AGPL source archive) from kit"
    fi
  fi
  if [ -f "${KIT}/brand/clipharbour-source.js" ] && grep -q 'github.com/sokolssslife-art' "${STACK_DIR}/brand/clipharbour-source.js" 2>/dev/null; then
    cp -p "${STACK_DIR}/brand/clipharbour-source.js" "${STACK_DIR}/brand/clipharbour-source.js.v3"
    cp -p "${KIT}/brand/clipharbour-source.js" "${STACK_DIR}/brand/"; log "  replaced v3 brand/clipharbour-source.js (GitHub link) with the kit v3.1 one (/source/...)"
  fi
fi
chmod 600 "${STACK_DIR}/.env"
[ -x "${STACK_DIR}/caddy-custom/caddy" ] || fail "caddy-custom/caddy missing or not executable; copy it from the kit stack/"
grep -qE "^name: ${PROJECT}\s*$" "${STACK_DIR}/docker-compose.yml" || fail "docker-compose.yml must start with 'name: ${PROJECT}' (pinned project name = volume names)"

if [ "${IPTRIAL}" -eq 1 ]; then
  cd "${STACK_DIR}"
  [ -f Caddyfile ] && cp -p Caddyfile Caddyfile.domain
  cp -p "${KIT}/Caddyfile.ip-http" Caddyfile
  T="http://127.0.0.1:${TPORT}"
  setenv() { if grep -qE "^$1=" .env; then sed -i "s|^$1=.*|$1=$2|" .env; else printf '%s=%s\n' "$1" "$2" >> .env; fi; }
  setenv APP_DOMAIN "127.0.0.1:${TPORT}"
  setenv PUBLIC_SCHEME http
  setenv HTTP_PUBLISH "127.0.0.1:${TPORT}"
  setenv HTTPS_PUBLISH "127.0.0.1:8443"
  setenv NOT_SECURED true
  setenv DISABLE_REGISTRATION true
  setenv RUN_CRON false
  for k in MAIN_URL FRONTEND_URL; do grep -qE "^${k}=" .env && setenv "${k}" "${T}"; done
  for k in NEXT_PUBLIC_BACKEND_URL BACKEND_URL; do grep -qE "^${k}=" .env && setenv "${k}" "${T}/api"; done
  log "  IP trial: .env now points to ${T} (Caddy published on 127.0.0.1:${TPORT} only; open with ssh -L ${TPORT}:127.0.0.1:${TPORT})"
fi

log "Step 6/9: stop the stack (volumes kept), build the overlay image, create volumes"
cd "${STACK_DIR}"
docker compose down --remove-orphans >/dev/null 2>&1 || true
docker build -q -f Dockerfile.clipharbour -t clipharbour-postiz:tiktok-compliant . >/dev/null
docker compose up --no-start >/dev/null
HELPER="$(docker compose config --images 2>/dev/null | grep -m1 '^caddy:' || echo 'caddy:2-alpine')"
copy_volume() { # <volume short name> <source dir in EX>
  local vol="${PROJECT}_$1" src="$2"
  docker volume inspect "${vol}" >/dev/null 2>&1 || fail "volume ${vol} does not exist (compose project name not ${PROJECT}?)"
  docker run --rm --network none --entrypoint /bin/sh -v "${vol}:/dst" -v "${src}:/src:ro" "${HELPER}" \
    -c 'find /dst -mindepth 1 -delete && cp -a /src/. /dst/' || fail "copy into ${vol} failed"
  log "  ${vol}: $(find "${src}" -type f | wc -l) files restored"
}
for v in postiz-uploads postiz-config; do
  SRC="$(find "${EX}/var/lib/docker/volumes" -maxdepth 2 -type d -path "*_${v}/_data" 2>/dev/null | head -n1 || true)"
  if [ -n "${SRC}" ]; then copy_volume "${v}" "${SRC}"; else log "  no ${v} data in this backup"; fi
done

log "Step 7/9: PostgreSQL — fresh databases, restore with ON_ERROR_STOP=1"
docker compose up -d postiz-postgres
H=""
for _ in $(seq 1 60); do
  H="$(docker inspect -f '{{.State.Health.Status}}' "${PG_CONTAINER}" 2>/dev/null || true)"
  [ "${H}" = "healthy" ] && break
  sleep 2
done
[ "${H}" = "healthy" ] || fail "PostgreSQL did not become healthy"
PG_USER="$( (grep -E '^POSTGRES_USER=' .env || echo 'POSTGRES_USER=postiz') | tail -n1 | cut -d= -f2)"
PSQL=(docker exec -i "${PG_CONTAINER}" psql -X -q -U "${PG_USER}" -d postgres -v ON_ERROR_STOP=1)
for db in ${DBS}; do
  case "${db}" in postgres|template0|template1) continue;; esac
  echo "DROP DATABASE IF EXISTS \"${db}\" WITH (FORCE);" | "${PSQL[@]}" >/dev/null || fail "could not drop database ${db}"
done
log "  dropped existing databases: ${DBS}"
# The dump re-creates every role. The role we are connected as (bootstrap superuser of this server) already exists
# and cannot be dropped, so only its DROP ROLE / CREATE ROLE lines are skipped; its ALTER ROLE (password) still runs.
ROLE_RE="$(printf '%s|' "${PG_USER}" ${PG_USER_DUMP} | sed 's/|$//')"
set +e
gunzip -c "${INNER}/postgres_all.sql.gz" | grep -vE "^(DROP ROLE IF EXISTS|CREATE ROLE) \"?(${ROLE_RE})\"?;$" | "${PSQL[@]}" > "${TMP}/psql.log" 2>&1
RC=$?
set -e
ERRS="$(grep -c 'ERROR' "${TMP}/psql.log" || true)"
cp "${TMP}/psql.log" "${STACK_DIR}/restore_psql_$(date +%Y%m%d_%H%M%S).log"
[ "${RC}" -eq 0 ] && [ "${ERRS}" -eq 0 ] || { grep -m5 ERROR "${TMP}/psql.log" >&2; fail "psql stopped (exit ${RC}, ${ERRS} ERROR lines) — see restore_psql_*.log"; }
log "  psql exit 0, ERROR lines: 0"

log "Step 8/9: start everything and wait until healthy"
docker compose up -d
ok=0
for _ in $(seq 1 60); do
  bad="$(docker compose ps --format '{{.Name}} {{.State}} {{.Health}}' | awk '$2!="running" || $3=="starting" || $3=="unhealthy"' | wc -l)"
  [ "${bad}" -eq 0 ] && { ok=1; break; }
  sleep 5
done
docker compose ps
[ "${ok}" -eq 1 ] || fail "not all containers are running/healthy after 5 minutes"

log "Step 9/9: counts (compare with the source server)"
DB_NAME="$( (grep -E '^POSTGRES_DB=' .env || echo 'POSTGRES_DB=postiz') | tail -n1 | cut -d= -f2)"
docker exec "${PG_CONTAINER}" psql -X -tA -U "${PG_USER}" -d "${DB_NAME}" -c \
  "select 'public_tables='||(select count(*) from information_schema.tables where table_schema='public')||' users='||(select count(*) from \"User\")||' organizations='||(select count(*) from \"Organization\")||' integrations='||(select count(*) from \"Integration\")||' posts='||(select count(*) from \"Post\")" || true
docker run --rm --network none --entrypoint /bin/sh -v "${PROJECT}_postiz-uploads:/u:ro" "${HELPER}" -c 'echo "upload_files=$(find /u -type f | wc -l)"'
log "Restore finished. Next: the checks in RESTORE_RUNBOOK.md section 10."
