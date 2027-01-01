# shellcheck shell=bash
# /usr/local/lib/clipharbour-alert.sh — sourced helper (ClipHarbour Own-Server Care kit v3, 31.12.2026).
# ch_alert <issue_id> <subject> <text> — at most one email per issue per hour.
# Care Plan: Job Card provides /root/.clipharbour_ops.env (root-only, chmod 600) with OPS_URL and ALERT_TOKEN for the
# alert relay. Without that file the alert is only written to the log (no email).
CH_STATE_DIR=/var/lib/clipharbour-health
ch_alert() {
  local id="$1" subj="$2" text="$3" now last hdr code
  mkdir -p "$CH_STATE_DIR"; chmod 700 "$CH_STATE_DIR"
  now=$(date +%s); last=$(cat "$CH_STATE_DIR/$id.last" 2>/dev/null || echo 0)
  if (( now - last < 3600 )); then echo "[skip] $id alerted $(( (now-last)/60 )) min ago"; return 0; fi
  if [[ ! -r /root/.clipharbour_ops.env ]]; then echo "[log-only] $id: $subj"; echo "$now" > "$CH_STATE_DIR/$id.last"; return 0; fi
  # shellcheck disable=SC1091
  set -a; . /root/.clipharbour_ops.env; set +a
  hdr=$(mktemp); chmod 600 "$hdr"; printf 'Authorization: Bearer %s\n' "$ALERT_TOKEN" > "$hdr"
  code=$(python3 -c 'import json,sys; print(json.dumps({"subject":sys.argv[1],"text":sys.argv[2]}))' "$subj" "$text" \
    | curl -sS -m 30 -o /dev/null -w '%{http_code}' -X POST -H @"$hdr" -H 'Content-Type: application/json' --data-binary @- "$OPS_URL/alert")
  rm -f "$hdr"; unset ALERT_TOKEN BACKUP_TOKEN
  if [[ "$code" == "200" ]]; then echo "$now" > "$CH_STATE_DIR/$id.last"; echo "[sent] $id"; else echo "[ERROR] alert $id HTTP $code"; fi
}
