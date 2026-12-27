#!/usr/bin/env bash
set -euo pipefail

# Read-only Qualcomm firmware extraction on first boot for Xiaomi Redmi Note 7 (xiaomi-lavender).
# NEVER writes to or modifies modem, bluetooth, dsp, vendor, persist, or bootloader partitions.

STAMP="/var/lib/lavender/firmware-extracted"
FW_DEST="/usr/lib/firmware/updates"
LOG_TAG="lavender-firmware"

log() { logger -t "${LOG_TAG}" -- "$*"; printf '[%s] %s\n' "${LOG_TAG}" "$*"; }

# Ensure all 3 panel compatible strings resolve to the shared lavender droid-juicer manifest
for variant in xiaomi,lavender-tianma.toml xiaomi,lavender-shenchao.toml xiaomi,lavender-boe.toml; do
  if [[ ! -e "/usr/share/droid-juicer/configs/${variant}" && -f /usr/share/droid-juicer/configs/xiaomi,lavender.toml ]]; then
    ln -sf xiaomi,lavender.toml "/usr/share/droid-juicer/configs/${variant}"
  fi
done

# Always ensure WCN3990 firmware-5.bin has PR #188 feature bits intact
if [[ -x /usr/lib/lavender/patch-ath10k-firmware.sh ]]; then
  /usr/lib/lavender/patch-ath10k-firmware.sh || true
fi

if [[ -f "${STAMP}" ]]; then
  exit 0
fi

# Skip gracefully inside QEMU / non-lavender environments
if [[ ! -d /dev/disk/by-partlabel ]] || [[ ! -e /dev/disk/by-partlabel/modem ]]; then
  log "Qualcomm by-partlabel partitions not present (VM or non-lavender host); skipping hardware blob extraction."
  exit 0
fi

mkdir -p "${FW_DEST}" "${FW_DEST}/qca" "${FW_DEST}/qcom/sdm660" /var/lib/lavender

# Prefer droid-juicer if installed
if command -v droid-juicer >/dev/null 2>&1; then
  log "Running droid-juicer read-only extraction..."
  droid-juicer --cleanup=false || true
fi

# Deterministic read-only fallback extractor (covers missing droid-juicer or EROFS vendor)
extract_ro_part() {
  local part_label="$1"
  local mnt_dir
  mnt_dir="$(mktemp -d)"
  local dev="/dev/disk/by-partlabel/${part_label}"
  if [[ ! -e "${dev}" ]]; then
    rmdir "${mnt_dir}"
    return 1
  fi
  if mount -o ro "${dev}" "${mnt_dir}" 2>/dev/null; then
    echo "${mnt_dir}"
    return 0
  fi
  rmdir "${mnt_dir}"
  return 1
}

if mnt="$(extract_ro_part modem)"; then
  log "Extracting modem & wlanmdsp blobs read-only from modem partition..."
  for pat in "mba.mbn" "modem.mdt" "modem.b*" "wlanmdsp.mbn"; do
    for f in "${mnt}/image/"${pat}; do
      [[ -f "$f" ]] && cp -an "$f" "${FW_DEST}/"
    done
  done
  umount "${mnt}" || true
  rmdir "${mnt}" || true
fi

if mnt="$(extract_ro_part bluetooth)"; then
  log "Extracting WCN3990 Bluetooth firmware read-only from bluetooth partition..."
  for pat in "crnv21.bin" "crbtfw21.tlv"; do
    for f in "${mnt}/image/"${pat}; do
      [[ -f "$f" ]] && cp -an "$f" "${FW_DEST}/qca/"
    done
  done
  umount "${mnt}" || true
  rmdir "${mnt}" || true
fi

if mnt="$(extract_ro_part vendor)"; then
  log "Extracting Adreno 512 ZAP shader read-only from vendor partition..."
  if [[ -f "${mnt}/firmware/a512_zap.mdt" ]] && command -v pil-squasher >/dev/null 2>&1; then
    if [[ ! -f "${FW_DEST}/a512_zap.mbn" ]]; then
      pil-squasher "${FW_DEST}/a512_zap.mbn" "${mnt}/firmware/a512_zap.mdt" || true
    fi
  elif [[ -f "${mnt}/firmware/a512_zap.mbn" ]]; then
    cp -an "${mnt}/firmware/a512_zap.mbn" "${FW_DEST}/"
  fi
  umount "${mnt}" || true
  rmdir "${mnt}" || true
fi

touch "${STAMP}"
log "Read-only firmware extraction complete. Triggering ath10k/remoteproc reprobe..."
modprobe -r ath10k_snoc 2>/dev/null || true
modprobe ath10k_snoc 2>/dev/null || true
