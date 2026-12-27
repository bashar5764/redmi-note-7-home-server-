#!/usr/bin/env bash
set -euo pipefail

# Zero-Knowledge Guided Linux/macOS Installer for Xiaomi Redmi Note 7 (xiaomi-lavender) Home Server OS.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
RELEASE_DIR="${1:-${ROOT_DIR}/out/release}"
PANEL="${PANEL:-}"

echo "============================================================"
echo "  Xiaomi Redmi Note 7 (lavender) 24/7 Home Server Installer"
echo "============================================================"

for cmd in adb fastboot; do
  command -v "${cmd}" >/dev/null 2>&1 || { echo "ERROR: '${cmd}' not found. Install android-tools / platform-tools." >&2; exit 1; }
done

if [[ -z "${PANEL}" ]]; then
  echo ""
  echo "Step 1: Detecting display panel (connect phone in TWRP/OrangeFox)..."
  if PANEL="$("${ROOT_DIR}/scripts/detect-panel.sh" 2>/dev/null)"; then
    echo "Auto-detected panel: ${PANEL}"
  else
    read -r -p "Could not auto-detect via ADB. Enter panel (tianma / shenchao / boe): " PANEL
  fi
fi

PANEL="${PANEL,,}"
case "${PANEL}" in
  tianma|shenchao|boe) ;;
  *) echo "ERROR: Invalid panel '${PANEL}'. Must be tianma, shenchao, or boe." >&2; exit 1 ;;
esac

BOOT_IMG="${RELEASE_DIR}/boot-${PANEL}.img"
VBMETA_IMG="${RELEASE_DIR}/vbmeta.img"
ROOTFS_XZ="${RELEASE_DIR}/debian-lavender-server-rootfs.img.xz"
ROOTFS_IMG="${ROOT_DIR}/out/debian-lavender-server.img"

[[ -f "${BOOT_IMG}" ]] || { echo "ERROR: Missing ${BOOT_IMG}" >&2; exit 1; }
[[ -f "${VBMETA_IMG}" ]] || { echo "ERROR: Missing ${VBMETA_IMG}" >&2; exit 1; }

if [[ ! -f "${ROOTFS_IMG}" && -f "${ROOTFS_XZ}" ]]; then
  echo "Decompressing ${ROOTFS_XZ}..."
  xz -dkc "${ROOTFS_XZ}" > "${ROOTFS_IMG}"
fi

echo ""
echo "WARNING: This will ERASE Android userdata on your Redmi Note 7."
echo "Qualcomm modem/bluetooth/dsp/persist partitions will NOT be modified."
read -r -p "Type YES to flash via fastboot: " confirm
[[ "${confirm}" == "YES" ]] || { echo "Cancelled."; exit 0; }

echo ""
read -r -p "Boot phone into FASTBOOT mode (Hold Power + Volume Down) and press Enter..."

PRODUCT="$(fastboot getvar product 2>&1 || true)"
echo "${PRODUCT}" | grep -qi 'lavender' || { echo "ERROR: Fastboot device is not lavender! (${PRODUCT})" >&2; exit 1; }

echo "Flashing vbmeta (AVB disabled)..."
fastboot --disable-verity --disable-verification flash vbmeta "${VBMETA_IMG}"

echo "Erasing dtbo..."
fastboot erase dtbo

echo "Flashing boot-${PANEL}.img..."
fastboot flash boot "${BOOT_IMG}"

if [[ -f "${ROOTFS_IMG}" ]]; then
  echo "Flashing Debian Home Server rootfs onto userdata..."
  fastboot flash userdata "${ROOTFS_IMG}"
else
  echo "[WARN] Rootfs image not found; flash debian-lavender-full-recovery-installer.zip in TWRP."
fi

echo "Rebooting into Lavender Home Server OS..."
fastboot reboot

echo ""
echo "Done! Keep USB-C connected, wait ~45 seconds, and run:"
echo "  ssh admin@172.16.42.1   (default password: lavender)"
echo "  sudo lavender-setup"
