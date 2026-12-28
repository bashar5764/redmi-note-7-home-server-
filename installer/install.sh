#!/usr/bin/env bash
set -euo pipefail

# Zero-Knowledge Guided Linux/macOS Installer for Xiaomi Redmi Note 7 (xiaomi-lavender) Home Server OS.
# Supports:
#   [1] Dual-Boot MicroSD Edition (Keeps Android untouched! Power=Android, Vol-Up+Power=Linux)
#   [2] Dedicated 24/7 Internal eMMC Edition (Wipes Android userdata for full internal storage)
#   [3] Restore TWRP / Uninstall Dual-Boot (Flashes backed-up TWRP recovery.img via fastboot)

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
MODE="${MODE:-}"
RELEASE_DIR="${1:-}"
PANEL="${PANEL:-}"

echo "======================================================================"
echo "  Xiaomi Redmi Note 7 (xiaomi-lavender) 24/7 Home Server Installer"
echo "======================================================================"

for cmd in adb fastboot; do
  command -v "${cmd}" >/dev/null 2>&1 || { echo "ERROR: '${cmd}' not found. Install android-tools / platform-tools." >&2; exit 1; }
done

if [[ -z "${MODE}" ]]; then
  echo ""
  echo "Choose installation mode:"
  echo "  [1] Dual-Boot MicroSD Edition (RECOMMENDED FOR BEGINNERS — Keeps Android untouched!)"
  echo "  [2] Dedicated 24/7 Internal eMMC Edition (Wipes Android userdata)"
  echo "  [3] Restore TWRP / Uninstall Dual-Boot (Flash original TWRP recovery.img back)"
  read -r -p "Enter 1, 2, or 3 [1]: " choice
  case "${choice:-1}" in
    1) MODE="dualboot-sd" ;;
    2) MODE="emmc" ;;
    3) MODE="restore-twrp" ;;
    *) echo "ERROR: Invalid choice '${choice}'." >&2; exit 1 ;;
  esac
fi

if [[ "${MODE}" == "restore-twrp" ]]; then
  echo ""
  echo "=== Restore TWRP / Uninstall Dual-Boot ==="
  read -r -p "Path to original TWRP recovery.img: " rec_img
  [[ -f "${rec_img}" ]] || { echo "ERROR: File not found: ${rec_img}" >&2; exit 1; }
  read -r -p "Optional path to backed-up dtbo.img (empty to skip): " dtbo_img

  read -r -p "Boot phone into FASTBOOT mode (Hold Power + Volume Down) and press Enter..."
  PRODUCT="$(fastboot getvar product 2>&1 || true)"
  echo "${PRODUCT}" | grep -qi 'lavender' || { echo "ERROR: Fastboot device is not lavender! (${PRODUCT})" >&2; exit 1; }

  fastboot flash recovery "${rec_img}"
  if [[ -n "${dtbo_img}" && -f "${dtbo_img}" ]]; then
    fastboot flash dtbo "${dtbo_img}"
  fi
  echo "Done! Hold Volume Up + Power on reboot to enter TWRP, or run 'fastboot reboot' for Android."
  exit 0
fi

if [[ -z "${RELEASE_DIR}" ]]; then
  if [[ "${MODE}" == "dualboot-sd" ]]; then
    RELEASE_DIR="${ROOT_DIR}/out/release-dualboot-sd"
  else
    RELEASE_DIR="${ROOT_DIR}/out/release"
  fi
fi

if [[ -z "${PANEL}" ]]; then
  echo ""
  echo "Step 1: Detecting display panel (connect phone in TWRP/OrangeFox or Android USB Debug)..."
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

VBMETA_IMG="${RELEASE_DIR}/vbmeta.img"

if [[ "${MODE}" == "dualboot-sd" ]]; then
  BOOT_IMG="${RELEASE_DIR}/boot-sd-${PANEL}.img"
  [[ -f "${BOOT_IMG}" ]] || { echo "ERROR: Missing ${BOOT_IMG}" >&2; exit 1; }
  [[ -f "${VBMETA_IMG}" ]] || { echo "ERROR: Missing ${VBMETA_IMG}" >&2; exit 1; }

  echo ""
  echo "=== Dual-Boot MicroSD Edition ==="
  echo "  - Android boot & internal userdata stay 100% UNTOUCHED!"
  echo "  - Linux kernel will be flashed to the 'recovery' slot."
  echo "  - Make sure you wrote 'debian-lavender-dualboot-sd-sdcard.img.xz' to your MicroSD card"
  echo "    using BalenaEtcher, Raspberry Pi Imager, or: xz -dc ...sdcard.img.xz | sudo dd of=/dev/sdX bs=4M status=progress"
  read -r -p "Type YES to flash Dual-Boot recovery slot via fastboot: " confirm
  [[ "${confirm}" == "YES" ]] || { echo "Cancelled."; exit 0; }

  read -r -p "Boot phone into FASTBOOT mode (Hold Power + Volume Down) and press Enter..."
  PRODUCT="$(fastboot getvar product 2>&1 || true)"
  echo "${PRODUCT}" | grep -qi 'lavender' || { echo "ERROR: Fastboot device is not lavender! (${PRODUCT})" >&2; exit 1; }

  fastboot --disable-verity --disable-verification flash vbmeta "${VBMETA_IMG}"
  fastboot erase dtbo
  fastboot flash recovery "${BOOT_IMG}"

  echo ""
  echo "Dual-Boot Setup Complete!"
  echo "  1. Insert your flashed MicroSD card into the Redmi Note 7."
  echo "  2. Hold VOLUME UP + POWER to boot Debian Home Server (release Power at splash)."
  echo "  3. Press POWER alone to boot your Android ROM untouched!"
  echo "  4. Plug USB-C and run: ssh admin@172.16.42.1  (password: lavender) -> sudo lavender-setup"
  exit 0
fi

# Dedicated Internal eMMC mode
BOOT_IMG="${RELEASE_DIR}/boot-${PANEL}.img"
ROOTFS_XZ="${RELEASE_DIR}/debian-lavender-server-rootfs.img.xz"
ROOTFS_IMG="${ROOT_DIR}/out/debian-lavender-server.img"

[[ -f "${BOOT_IMG}" ]] || { echo "ERROR: Missing ${BOOT_IMG}" >&2; exit 1; }
[[ -f "${VBMETA_IMG}" ]] || { echo "ERROR: Missing ${VBMETA_IMG}" >&2; exit 1; }

if [[ ! -f "${ROOTFS_IMG}" && -f "${ROOTFS_XZ}" ]]; then
  echo "Decompressing ${ROOTFS_XZ}..."
  xz -dkc "${ROOTFS_XZ}" > "${ROOTFS_IMG}"
fi

echo ""
echo "WARNING: Dedicated eMMC mode will ERASE Android userdata on your Redmi Note 7."
echo "Qualcomm modem/bluetooth/dsp/persist partitions will NOT be modified."
read -r -p "Type YES to flash via fastboot: " confirm
[[ "${confirm}" == "YES" ]] || { echo "Cancelled."; exit 0; }

read -r -p "Boot phone into FASTBOOT mode (Hold Power + Volume Down) and press Enter..."
PRODUCT="$(fastboot getvar product 2>&1 || true)"
echo "${PRODUCT}" | grep -qi 'lavender' || { echo "ERROR: Fastboot device is not lavender! (${PRODUCT})" >&2; exit 1; }

fastboot --disable-verity --disable-verification flash vbmeta "${VBMETA_IMG}"
fastboot erase dtbo
fastboot flash boot "${BOOT_IMG}"

if [[ -f "${ROOTFS_IMG}" ]]; then
  fastboot flash userdata "${ROOTFS_IMG}"
else
  echo "[WARN] Rootfs image not found; flash debian-lavender-full-recovery-installer.zip in TWRP."
fi

fastboot reboot

echo ""
echo "Done! Keep USB-C connected, wait ~45 seconds, and run:"
echo "  ssh admin@172.16.42.1   (default password: lavender)"
echo "  sudo lavender-setup"
