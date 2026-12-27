#!/usr/bin/env bash
set -euo pipefail

# Self-Healing WCN3990 Wi-Fi Connectivity Watchdog for Xiaomi Redmi Note 7 (xiaomi-lavender).
# Monitors wlan0, default gateway reachability, and dmesg for fatal qcom-q6v5-mss remoteproc
# crashes. Attempts non-reboot NetworkManager reconnect first; falls back to rate-limited
# clean reboot (max 3 reboots/hour boot-loop guard) ONLY if a fatal modem PIL crash occurs.

STATE_DIR="/var/lib/lavender"
REBOOT_LOG="${STATE_DIR}/watchdog-reboots.log"
MAX_REBOOTS_PER_HOUR=3
LOG_TAG="lavender-net-watchdog"

mkdir -p "${STATE_DIR}"
log() { logger -t "${LOG_TAG}" -- "$*"; printf '[%s] %s\n' "${LOG_TAG}" "$*"; }

# Skip if no wlan0 interface exists (e.g., QEMU VM or Ethernet-only host)
if ! ip link show wlan0 >/dev/null 2>&1; then
  exit 0
fi

# Skip if no Wi-Fi profile has been configured yet (first-boot USB-only setup phase)
if ! nmcli -t -f TYPE connection show 2>/dev/null | grep -q '^802-11-wireless$'; then
  exit 0
fi

# 1. Detect unrecoverable WCN3990 / qcom-q6v5-mss fatal remoteproc crash in dmesg
if dmesg 2>/dev/null | grep -Eq 'qcom-q6v5-mss.*fatal error|remoteproc.*crash detected.*4080000\.remoteproc'; then
  log "CRITICAL: Fatal qcom-q6v5-mss remoteproc crash detected in dmesg!"

  now_ts="$(date +%s)"
  cutoff=$((now_ts - 3600))
  recent_count=0
  if [[ -f "${REBOOT_LOG}" ]]; then
    tmp_log="$(mktemp)"
    while read -r ts; do
      [[ "${ts}" =~ ^[0-9]+$ ]] || continue
      if (( ts >= cutoff )); then
        echo "${ts}" >> "${tmp_log}"
        recent_count=$((recent_count + 1))
      fi
    done < "${REBOOT_LOG}"
    mv -f "${tmp_log}" "${REBOOT_LOG}"
  fi

  if (( recent_count >= MAX_REBOOTS_PER_HOUR )); then
    log "Boot-loop guard active (${recent_count}/${MAX_REBOOTS_PER_HOUR} reboots in last hour); refusing auto-reboot. Connect via USB-C SSH 172.16.42.1."
    exit 0
  fi

  echo "${now_ts}" >> "${REBOOT_LOG}"
  /usr/lib/lavender/alert-send.sh warning "Wi-Fi Modem Crash Auto-Recovery" \
    "Detected fatal qcom-q6v5-mss crash. Executing rate-limited reboot ($((recent_count + 1))/${MAX_REBOOTS_PER_HOUR} this hour)." || true
  sync
  systemctl reboot
  exit 0
fi

# 2. Check default gateway reachability via wlan0
GW="$(ip route show dev wlan0 default 2>/dev/null | awk '{print $3; exit}' || true)"
if [[ -n "${GW}" ]] && ping -c 2 -W 3 -I wlan0 "${GW}" >/dev/null 2>&1; then
  exit 0
fi

log "Wi-Fi connectivity lost (gateway=${GW:-none}); attempting non-reboot NetworkManager recovery..."
nmcli radio wifi on >/dev/null 2>&1 || true
nmcli device disconnect wlan0 >/dev/null 2>&1 || true
sleep 2
nmcli device connect wlan0 >/dev/null 2>&1 || systemctl restart NetworkManager || true
sleep 5

GW="$(ip route show dev wlan0 default 2>/dev/null | awk '{print $3; exit}' || true)"
if [[ -n "${GW}" ]] && ping -c 2 -W 3 -I wlan0 "${GW}" >/dev/null 2>&1; then
  log "Wi-Fi recovered cleanly without reboot (gateway=${GW})."
else
  log "Wi-Fi still unreachable after reconnect attempt; will retry next cycle (USB-C SSH remains active on 172.16.42.1)."
fi
