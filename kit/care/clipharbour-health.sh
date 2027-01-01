#!/usr/bin/env bash
# /usr/local/bin/clipharbour-health.sh — ClipHarbour Own-Server Care health check (kit v3, 31.12.2026). Cron: every 5 min.
# Checks: 5 containers running/healthy, sign-in page 200, root disk < 85%, newest backup < 26 h, HTTPS certificate >= 14 days.
# One email per issue per hour at most (clipharbour-alert.sh). Test: CH_FORCE_FAIL=1 / CH_BACKUP_MAX_AGE_H=0 / CH_SSL_MIN_DAYS=400
# Install: sudo install -m 700 care/clipharbour-health.sh /usr/local/bin/ && sudo install -m 600 care/clipharbour-alert.sh /usr/local/lib/
#          echo '*/5 * * * * root /usr/local/bin/clipharbour-health.sh >> /var/log/clipharbour-health.log 2>&1' | sudo tee /etc/cron.d/clipharbour-health
set -uo pipefail
# shellcheck disable=SC1091
. /usr/local/lib/clipharbour-alert.sh
STACK_DIR="${STACK_DIR:-/opt/clipharbour}"
DOMAIN="${CH_DOMAIN:-$(grep -E '^APP_DOMAIN=' "$STACK_DIR/.env" 2>/dev/null | tail -1 | cut -d= -f2)}"
ts=$(date '+%F %T %Z'); issues=0
check() { # id, ok(0/1), message
  if [[ "$2" == 1 ]]; then rm -f "$CH_STATE_DIR/$1.last"; else issues=$((issues+1)); echo "[$ts] FAIL $1: $3"; ch_alert "$1" "ClipHarbour $DOMAIN: $3" "$3

Time: $ts
Server: $(hostname), https://$DOMAIN
Checks: containers, sign-in page, disk, backup age, certificate expiry. Next alert for this issue at most in 1 hour.
— ClipHarbour health check (/usr/local/bin/clipharbour-health.sh)"; fi; }
mkdir -p "$CH_STATE_DIR"
for c in postiz postiz-postgres postiz-redis temporal clipharbour-caddy; do
  st=$(docker inspect -f '{{.State.Status}} {{if .State.Health}}{{.State.Health.Status}}{{end}}' "$c" 2>/dev/null || echo "missing")
  if [[ "$st" == running* && "$st" != *unhealthy* ]]; then check "container_$c" 1 ""; else check "container_$c" 0 "Container $c is not healthy ($st)"; fi
done
code=$(curl -s -m 20 -o /dev/null -w '%{http_code}' "https://$DOMAIN/auth/login" || echo 000)
if [[ "$code" == 200 ]]; then check login_https 1 ""; else check login_https 0 "Sign-in page https://$DOMAIN/auth/login returned HTTP $code"; fi
pct=$(df --output=pcent / | tail -1 | tr -dc 0-9)
if (( pct < 85 )); then check disk_root 1 ""; else check disk_root 0 "Root disk is $pct% full (limit 85%)"; fi
# Backup freshness: newest local encrypted backup must be younger than CH_BACKUP_MAX_AGE_H hours (default 26)
BK="${CH_BACKUP_DIR:-/var/backups/clipharbour}"; maxh="${CH_BACKUP_MAX_AGE_H:-26}"
nb=$(ls -1t "$BK"/clipharbour_*.tar 2>/dev/null | head -1)
if [[ -z "$nb" ]]; then check backup_fresh 0 "No backup found in $BK"
else
  age_min=$(( ( $(date +%s) - $(stat -c %Y "$nb") ) / 60 ))
  if (( age_min < maxh * 60 )); then check backup_fresh 1 ""; else check backup_fresh 0 "Newest backup $(basename "$nb") is $((age_min/60)) h $((age_min%60)) min old (limit ${maxh} h)"; fi
fi
# HTTPS certificate expiry: at least CH_SSL_MIN_DAYS days left (default 14)
mind="${CH_SSL_MIN_DAYS:-14}"
for host in $DOMAIN; do
  end=$(echo | timeout 20 openssl s_client -connect "$host:443" -servername "$host" 2>/dev/null | openssl x509 -noout -enddate 2>/dev/null | cut -d= -f2)
  if [[ -z "$end" ]]; then check "ssl_$host" 0 "Could not read the HTTPS certificate of $host"; continue; fi
  days=$(( ( $(date -d "$end" +%s) - $(date +%s) ) / 86400 ))
  if (( days >= mind )); then check "ssl_$host" 1 ""; else check "ssl_$host" 0 "HTTPS certificate of $host expires in $days days ($end); limit $mind days"; fi
done
if [[ "${CH_FORCE_FAIL:-0}" == 1 ]]; then check test_forced 0 "TEST forced failure — health alert path check"; fi
(( issues == 0 )) && echo "[$ts] OK: containers, login 200, disk $pct%, backup ${age_min:-?} min old, certificate >= $mind days"
exit 0
