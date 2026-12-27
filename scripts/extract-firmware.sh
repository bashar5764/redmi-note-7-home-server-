#!/usr/bin/env bash
set -euo pipefail

# Offline read-only Qualcomm firmware extractor via TWRP/OrangeFox ADB into firmware/
# (NEVER committed to git — firmware/* is gitignored).
# Optional fallback if you prefer staging blobs on PC rather than automatic on-device droid-juicer.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

require_cmd adb
DEST="${ROOT_DIR}/firmware/extracted-lavender"
mkdir -p "${DEST}/qca" "${DEST}/qcom/sdm660"

log "Checking ADB connection (boot phone into TWRP/OrangeFox)..."
adb get-state >/dev/null 2>&1 || die "No ADB device detected. Boot Redmi Note 7 into TWRP/OrangeFox first."

adb shell '
  set -e
  mkdir -p /tmp/fw-ro/modem /tmp/fw-ro/bt /tmp/fw-ro/vendor /tmp/fw-out/qca
  mount -o ro /dev/block/bootdevice/by-name/modem /tmp/fw-ro/modem 2>/dev/null || true
  mount -o ro /dev/block/bootdevice/by-name/bluetooth /tmp/fw-ro/bt 2>/dev/null || true
  mount -o ro /dev/block/bootdevice/by-name/vendor /tmp/fw-ro/vendor 2>/dev/null || true
  cp -a /tmp/fw-ro/modem/image/mba.mbn /tmp/fw-ro/modem/image/modem.* /tmp/fw-ro/modem/image/wlanmdsp.mbn /tmp/fw-out/ 2>/dev/null || true
  cp -a /tmp/fw-ro/bt/image/crnv21.bin /tmp/fw-ro/bt/image/crbtfw21.tlv /tmp/fw-out/qca/ 2>/dev/null || true
  cp -a /tmp/fw-ro/vendor/firmware/a512_zap.* /tmp/fw-out/ 2>/dev/null || true
  umount /tmp/fw-ro/modem /tmp/fw-ro/bt /tmp/fw-ro/vendor 2>/dev/null || true
'

adb pull /tmp/fw-out/. "${DEST}/"
adb shell 'rm -rf /tmp/fw-ro /tmp/fw-out'

log "Read-only Qualcomm blobs extracted locally to ${DEST} (gitignored — do NOT commit)."
