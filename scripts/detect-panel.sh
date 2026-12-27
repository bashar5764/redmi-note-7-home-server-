#!/usr/bin/env bash
set -euo pipefail

# Detects Xiaomi Redmi Note 7 (xiaomi-lavender) display panel variant (tianma | shenchao | boe)
# via ADB (in TWRP/OrangeFox or Android) from /proc/cmdline.

command -v adb >/dev/null 2>&1 || { echo "ERROR: adb not installed" >&2; exit 1; }

PANEL_LINE="$(adb shell "grep -o 'mdss_mdp[^ ]*' /proc/cmdline" 2>/dev/null | tr -d '\r' || true)"
if [[ -z "${PANEL_LINE}" ]]; then
  echo "ERROR: Could not read mdss_mdp.panel from device via ADB. Ensure phone is in TWRP/OrangeFox or has USB debugging enabled." >&2
  exit 1
fi

echo "Raw cmdline panel string: ${PANEL_LINE}" >&2
case "${PANEL_LINE,,}" in
  *tianma*)   echo "tianma" ;;
  *shenchao*) echo "shenchao" ;;
  *boe*|*td4320*) echo "boe" ;;
  *)
    echo "ERROR: Unrecognized panel string: ${PANEL_LINE}" >&2
    exit 1
    ;;
esac
