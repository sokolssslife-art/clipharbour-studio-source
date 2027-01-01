#!/usr/bin/env bash
# /usr/local/bin/clipharbour-offsite-r2.sh — ClipHarbour Own-Server Care: encrypted off-VPS backup copy (kit v3, 31.12.2026).
# Copies the newest ENCRYPTED backup (clipharbour_*.tar + .sha256 from backup_clipharbour.sh) to the client's own
# Cloudflare R2 bucket over the S3 API (curl --aws-sigv4, no extra software), then checks the stored size.
# Refuses an archive that contains any unencrypted part. Retention: set a 30-day lifecycle rule on the bucket.
# Settings (root-only): /root/.clipharbour_offsite.env, chmod 600:
#   R2_ACCOUNT_ID=...  R2_ACCESS_KEY_ID=...  R2_SECRET_ACCESS_KEY=...  R2_BUCKET=clipharbour-backups  R2_PREFIX=server/
#   (an R2 API token limited to "Object Read & Write" on this one bucket)
# Cron (after the 03:15 backup): echo '40 3 * * * root /usr/local/bin/clipharbour-offsite-r2.sh >> /var/log/clipharbour-offsite.log 2>&1' | sudo tee /etc/cron.d/clipharbour-offsite
set -uo pipefail
# shellcheck disable=SC1091
. /usr/local/lib/clipharbour-alert.sh
BK="${CH_BACKUP_DIR:-/var/backups/clipharbour}"; CONF=/root/.clipharbour_offsite.env; ts=$(date '+%F %T %Z')
fail() { echo "[$ts] ERROR $1"; ch_alert offsite_backup "Off-server backup to R2 FAILED" "$1
Time: $ts
— /usr/local/bin/clipharbour-offsite-r2.sh"; exit 1; }
[[ -r "$CONF" ]] || fail "settings file $CONF missing"
[[ "$(stat -c %a "$CONF")" == 600 ]] || fail "$CONF must be chmod 600"
set -a
# shellcheck disable=SC1090
. "$CONF"
set +a
for v in R2_ACCOUNT_ID R2_ACCESS_KEY_ID R2_SECRET_ACCESS_KEY R2_BUCKET; do [[ -n "${!v:-}" ]] || fail "$v empty in $CONF"; done
f=$(ls -1t "$BK"/clipharbour_*.tar 2>/dev/null | head -1)
[[ -n "$f" ]] || fail "no local backup found in $BK"
# every data file inside must be encrypted (*.enc)
plain=$(tar -tf "$f" | grep -vE '/$' | grep -vE '\.enc$' || true)
[[ -z "$plain" ]] || fail "refusing to upload $f: unencrypted parts: $(echo "$plain" | tr '\n' ' ')"
if [[ -f "$f.sha256" ]]; then [[ "$(awk 'NR==1{print $1}' "$f.sha256")" == "$(sha256sum "$f" | awk '{print $1}')" ]] || fail "checksum mismatch for $f"; fi
cfg=$(mktemp); chmod 600 "$cfg"; trap 'rm -f "$cfg"' EXIT
printf 'user = "%s:%s"\naws-sigv4 = "aws:amz:auto:s3"\n' "$R2_ACCESS_KEY_ID" "$R2_SECRET_ACCESS_KEY" > "$cfg"
unset R2_SECRET_ACCESS_KEY
base="https://${R2_ACCOUNT_ID}.r2.cloudflarestorage.com/${R2_BUCKET}/${R2_PREFIX:-server/}"
for p in "$f" "$f.sha256"; do
  [[ -f "$p" ]] || continue
  n=$(basename "$p"); size=$(stat -c %s "$p")
  curl -sS --fail -m 900 -K "$cfg" -T "$p" "$base$n" -o /dev/null || fail "upload $n failed"
  rsz=$(curl -sS --fail -m 60 -K "$cfg" -I "$base$n" | tr -d '\r' | awk 'tolower($1)=="content-length:"{print $2}')
  [[ "$rsz" == "$size" ]] || fail "size mismatch for $n: local $size, R2 ${rsz:-none}"
  echo "[$ts] OK $n -> r2://${R2_BUCKET}/${R2_PREFIX:-server/}$n ($size bytes verified)"
done
