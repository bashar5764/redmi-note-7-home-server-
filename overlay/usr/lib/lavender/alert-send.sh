#!/usr/bin/env bash
set -euo pipefail

# Unified alert dispatcher for Lavender Home Server (Telegram, ntfy.sh, Generic Webhook).
# Usage: alert-send.sh "<severity>" "<title>" "<message>"

SEVERITY="${1:-info}"
TITLE="${2:-Lavender Server Alert}"
MESSAGE="${3:-}"
CONF="${LAVENDER_ALERTS_CONF:-/etc/lavender/alerts.conf}"
HOST="$(hostname 2>/dev/null || echo lavender)"

if [[ -f "${CONF}" ]]; then
  # shellcheck disable=SC1090
  source "${CONF}"
fi

TELEGRAM_ENABLED="${TELEGRAM_ENABLED:-0}"
NTFY_ENABLED="${NTFY_ENABLED:-0}"
WEBHOOK_ENABLED="${WEBHOOK_ENABLED:-0}"

SENT=0
FAILED=0
FULL_TEXT="[${HOST}] [${SEVERITY^^}] ${TITLE}: ${MESSAGE}"

logger -t lavender-alert "${FULL_TEXT}" || true

if [[ "${TELEGRAM_ENABLED}" == "1" && -n "${TELEGRAM_BOT_TOKEN:-}" && -n "${TELEGRAM_CHAT_ID:-}" ]]; then
  if curl -fsS --max-time 10 -X POST \
    "https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN}/sendMessage" \
    --data-urlencode "chat_id=${TELEGRAM_CHAT_ID}" \
    --data-urlencode "text=${FULL_TEXT}" >/dev/null 2>&1; then
    SENT=$((SENT + 1))
  else
    FAILED=$((FAILED + 1))
  fi
fi

if [[ "${NTFY_ENABLED}" == "1" && -n "${NTFY_URL:-}" ]]; then
  NTFY_ARGS=(-fsS --max-time 10 -H "Title: ${HOST} - ${TITLE}" -H "Priority: $( [[ "${SEVERITY}" == "critical" ]] && echo urgent || echo default )")
  if [[ -n "${NTFY_TOKEN:-}" ]]; then
    NTFY_ARGS+=(-H "Authorization: Bearer ${NTFY_TOKEN}")
  fi
  if curl "${NTFY_ARGS[@]}" -d "${MESSAGE}" "${NTFY_URL}" >/dev/null 2>&1; then
    SENT=$((SENT + 1))
  else
    FAILED=$((FAILED + 1))
  fi
fi

if [[ "${WEBHOOK_ENABLED}" == "1" && -n "${WEBHOOK_URL:-}" ]]; then
  PAYLOAD="$(python3 -c 'import json,sys; print(json.dumps({"host":sys.argv[1],"severity":sys.argv[2],"title":sys.argv[3],"message":sys.argv[4]}))' "${HOST}" "${SEVERITY}" "${TITLE}" "${MESSAGE}")"
  WH_ARGS=(-fsS --max-time 10 -H "Content-Type: application/json")
  if [[ -n "${WEBHOOK_BEARER_TOKEN:-}" ]]; then
    WH_ARGS+=(-H "Authorization: Bearer ${WEBHOOK_BEARER_TOKEN}")
  fi
  if curl "${WH_ARGS[@]}" -d "${PAYLOAD}" "${WEBHOOK_URL}" >/dev/null 2>&1; then
    SENT=$((SENT + 1))
  else
    FAILED=$((FAILED + 1))
  fi
fi

if (( SENT == 0 && FAILED == 0 )); then
  echo "[lavender-alert] No alert backends enabled in ${CONF}; logged locally."
  exit 0
fi

echo "[lavender-alert] Dispatched alert (sent=${SENT}, failed=${FAILED})"
(( FAILED == 0 ))
