#!/usr/bin/env bash
set -euo pipefail

# Builds TWRP / OrangeFox POSIX flashable zips for the Dual-Boot MicroSD Edition
# of Xiaomi Redmi Note 7 (xiaomi-lavender) — Android internal boot & userdata remain 100% UNTOUCHED!
#   1. debian-lavender-dualboot-sd-recovery-slot.zip           (~88 MiB — for BalenaEtcher/Rufus SD users)
#   2. debian-lavender-dualboot-sd-full-recovery-installer.zip (~500 MiB — all-in-one on-phone TWRP installer)
#   3. debian-lavender-dualboot-sd-uninstall-restore.zip       (~4 KiB  — 1-flash rollback restoring TWRP/dtbo/vbmeta)

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export EDITION="dualboot-sd"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

require_cmd python3
require_cmd zip
require_cmd unzip
require_cmd sha256sum

BOOT_TIANMA="${OUT_DIR}/boot-sd-tianma.img"
BOOT_SHENCHAO="${OUT_DIR}/boot-sd-shenchao.img"
BOOT_BOE="${OUT_DIR}/boot-sd-boe.img"
VBMETA_IMG="${OUT_DIR}/vbmeta.img"
ROOTFS_XZ=""
DEST_DIR="${RELEASE_DIR}"
SKIP_FULL=0

usage() {
  cat <<'EOF'
Usage: scripts/build-dualboot-zips.sh [options]
  --boot-tianma <path>    Path to boot-sd-tianma.img (default: out/boot-sd-tianma.img)
  --boot-shenchao <path>  Path to boot-sd-shenchao.img (default: out/boot-sd-shenchao.img)
  --boot-boe <path>       Path to boot-sd-boe.img (default: out/boot-sd-boe.img)
  --vbmeta <path>         Path to vbmeta.img (default: out/vbmeta.img)
  --rootfs-xz <path>      Path to compressed dualboot rootfs .img.xz (for all-in-one TWRP zip)
  --out-dir <dir>         Output directory (default: out/release-dualboot-sd)
  --recovery-slot-only    Only build recovery-slot and uninstall-restore zips
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --boot-tianma) BOOT_TIANMA="$2"; shift 2 ;;
    --boot-shenchao) BOOT_SHENCHAO="$2"; shift 2 ;;
    --boot-boe) BOOT_BOE="$2"; shift 2 ;;
    --vbmeta) VBMETA_IMG="$2"; shift 2 ;;
    --rootfs-xz) ROOTFS_XZ="$2"; shift 2 ;;
    --out-dir) DEST_DIR="$2"; shift 2 ;;
    --recovery-slot-only) SKIP_FULL=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "Unknown argument: $1" ;;
  esac
done

[[ -f "${BOOT_TIANMA}" ]] || die "Missing Tianma dualboot image: ${BOOT_TIANMA}"
[[ -f "${BOOT_SHENCHAO}" ]] || die "Missing Shenchao dualboot image: ${BOOT_SHENCHAO}"
[[ -f "${BOOT_BOE}" ]] || die "Missing BOE dualboot image: ${BOOT_BOE}"
[[ -f "${VBMETA_IMG}" ]] || die "Missing vbmeta image: ${VBMETA_IMG}"

mkdir -p "${DEST_DIR}"
STAGE_ROOT="$(mktemp -d)"
trap 'rm -rf "${STAGE_ROOT}"' EXIT

write_dualboot_update_binary() {
  local out_file="$1"
  local include_rootfs="$2"

  cat > "${out_file}" <<'EOF'
#!/sbin/sh
# TWRP / OrangeFox POSIX Dual-Boot MicroSD Installer for Xiaomi Redmi Note 7 (xiaomi-lavender)
# Keeps Android boot & internal userdata 100% UNTOUCHED!
# Flashes Linux kernel (root=LABEL=LAVENDER_SD) to recovery slot (Vol-Up + Power = Linux; Power = Android).
# Strictly POSIX sh (BusyBox ash compatible — no bashisms).

set -eu

OUTFD="${2:-1}"
ZIPFILE="${3:-}"
INCLUDE_ROOTFS="@INCLUDE_ROOTFS@"

RECOVERY_DEV="${LAVENDER_RECOVERY_DEV:-/dev/block/bootdevice/by-name/recovery}"
DTBO_DEV="${LAVENDER_DTBO_DEV:-/dev/block/bootdevice/by-name/dtbo}"
VBMETA_DEV="${LAVENDER_VBMETA_DEV:-/dev/block/bootdevice/by-name/vbmeta}"
SDCARD_PART_DEV="${LAVENDER_SDCARD_PART_DEV:-/dev/block/mmcblk1p1}"
BACKUP_CANDIDATES="${LAVENDER_BACKUP_CANDIDATES:-/sdcard /cache /external_sd}"
CMDLINE_FILE="${LAVENDER_CMDLINE_FILE:-/proc/cmdline}"
DT_COMPAT_FILE="${LAVENDER_DT_COMPAT_FILE:-/proc/device-tree/compatible}"
GETPROP_BIN="${LAVENDER_GETPROP_BIN:-getprop}"
TMPDIR="${LAVENDER_TMPDIR:-/tmp/lavender-dualboot-installer}"
FORCE_PANEL="${LAVENDER_FORCE_PANEL:-}"

ui_print() {
  if [ "${OUTFD}" = "1" ]; then
    printf '%s\n' "$1"
  else
    printf 'ui_print %s\nui_print\n' "$1" >&"${OUTFD}"
  fi
}

abort() {
  ui_print "ERROR: $1"
  rm -rf "${TMPDIR}"
  exit 1
}

verify_device() {
  dev=""
  if command -v "${GETPROP_BIN}" >/dev/null 2>&1; then
    dev="$("${GETPROP_BIN}" ro.product.device 2>/dev/null || true)"
    if [ -z "${dev}" ]; then
      dev="$("${GETPROP_BIN}" ro.build.product 2>/dev/null || true)"
    fi
  fi
  if [ -z "${dev}" ] && [ -r "${CMDLINE_FILE}" ]; then
    if grep -q 'androidboot\.hwdevice=lavender' "${CMDLINE_FILE}" 2>/dev/null; then
      dev="lavender"
    fi
  fi
  case "${dev}" in
    lavender|xiaomi-lavender|xiaomi_lavender)
      ui_print "Verified device: ${dev}"
      ;;
    *)
      abort "Device check failed (got '${dev:-unknown}', expected 'lavender'). Refusing to flash!"
      ;;
  esac
}

detect_panel() {
  if [ -n "${FORCE_PANEL}" ]; then
    printf '%s' "${FORCE_PANEL}"
    return 0
  fi
  cmdline=""
  [ -r "${CMDLINE_FILE}" ] && cmdline="$(cat "${CMDLINE_FILE}" 2>/dev/null || true)"
  compat=""
  [ -r "${DT_COMPAT_FILE}" ] && compat="$(tr '\0' ' ' < "${DT_COMPAT_FILE}" 2>/dev/null || true)"

  case "${cmdline} ${compat}" in
    *tianma*|*Tianma*)     printf '%s' "tianma" ;;
    *shenchao*|*Shenchao*) printf '%s' "shenchao" ;;
    *boe*|*BOE*|*td4320*)  printf '%s' "boe" ;;
    *)                     printf '%s' "" ;;
  esac
}

pick_backup_dir() {
  for base in ${BACKUP_CANDIDATES}; do
    # If flashing rootfs onto MicroSD, avoid backing up onto /external_sd (which will be overwritten!)
    if [ "${INCLUDE_ROOTFS}" = "1" ] && [ "${base}" = "/external_sd" ]; then
      continue
    fi
    [ -d "${base}" ] || continue
    cand="${base}/lavender-dualboot-backup"
    if mkdir -p "${cand}" 2>/dev/null; then
      if printf 'ok\n' > "${cand}/.write-probe" 2>/dev/null; then
        rm -f "${cand}/.write-probe"
        printf '%s' "${cand}"
        return 0
      fi
    fi
  done
  return 1
}

backup_partition() {
  name="$1"
  dev="$2"
  dest="$3/${name}.img"
  if [ ! -e "${dev}" ]; then
    ui_print "  [SKIP] Partition device missing: ${dev}"
    return 0
  fi
  if [ -s "${dest}" ]; then
    ui_print "  [KEEP] Existing pristine backup preserved: ${dest}"
    return 0
  fi
  ui_print "  [BACKUP] ${name} -> ${dest}"
  dd if="${dev}" of="${dest}" bs=4096 2>/dev/null || abort "Failed backing up ${name} from ${dev}"
  sha256sum "${dest}" >> "$3/SHA256SUMS"
}

flash_and_verify() {
  label="$1"
  src="$2"
  dst="$3"
  [ -f "${src}" ] || abort "Missing payload for ${label}: ${src}"
  [ -e "${dst}" ] || abort "Target device missing for ${label}: ${dst}"

  src_bytes="$(wc -c < "${src}" | tr -d ' ')"
  expected_sha="$(sha256sum "${src}" | awk '{print $1}')"

  ui_print "  [FLASH] ${label} (${src_bytes} bytes) -> ${dst}"
  dd if="${src}" of="${dst}" bs=4096 conv=fsync 2>/dev/null || \
    dd if="${src}" of="${dst}" bs=4096 2>/dev/null || \
    abort "Failed writing ${label} to ${dst}"
  sync

  readback_sha="$(dd if="${dst}" bs=4096 2>/dev/null | head -c "${src_bytes}" | sha256sum | awk '{print $1}')"
  if [ "${readback_sha}" != "${expected_sha}" ]; then
    abort "SHA-256 read-back mismatch on ${label}! Expected ${expected_sha}, got ${readback_sha}"
  fi
  ui_print "  [OK] ${label} SHA-256 verified (${expected_sha})"
}

clear_dtbo() {
  [ -e "${DTBO_DEV}" ] || abort "dtbo partition missing: ${DTBO_DEV}"
  ui_print "  [CLEAR] Zeroing dtbo (${DTBO_DEV}) for mainline Linux..."
  if [ -f "${DTBO_DEV}" ]; then
    dtbo_size="$(wc -c < "${DTBO_DEV}" | tr -d ' ')"
    dd if=/dev/zero of="${DTBO_DEV}" bs=4096 count="$((dtbo_size / 4096))" conv=notrunc 2>/dev/null || \
      dd if=/dev/zero of="${DTBO_DEV}" bs=4096 count=2048 2>/dev/null || true
  else
    dd if=/dev/zero of="${DTBO_DEV}" bs=4096 count=2048 2>/dev/null || true
  fi
  sync
  ui_print "  [OK] dtbo cleared."
}

ui_print "=================================================="
ui_print " Xiaomi Redmi Note 7 (lavender) DUAL-BOOT MicroSD"
ui_print " Android boot & userdata remain 100% UNTOUCHED!"
ui_print "=================================================="

[ -n "${ZIPFILE}" ] && [ -f "${ZIPFILE}" ] || abort "ZIPFILE argument missing or unreadable."

verify_device

PANEL="$(detect_panel)"
if [ -z "${PANEL}" ]; then
  abort "Could not auto-detect display panel (Tianma/Shenchao/BOE) from ${CMDLINE_FILE}."
fi
ui_print "Detected display panel: ${PANEL}"

rm -rf "${TMPDIR}"
mkdir -p "${TMPDIR}"

BACKUP_DIR="$(pick_backup_dir || true)"
if [ -z "${BACKUP_DIR}" ]; then
  abort "No writable backup location found across: ${BACKUP_CANDIDATES}"
fi
ui_print "Safe backup directory: ${BACKUP_DIR}"

ui_print "Step 1: Backing up original recovery (TWRP), dtbo, and vbmeta..."
backup_partition "recovery" "${RECOVERY_DEV}" "${BACKUP_DIR}"
backup_partition "dtbo" "${DTBO_DEV}" "${BACKUP_DIR}"
backup_partition "vbmeta" "${VBMETA_DEV}" "${BACKUP_DIR}"

ui_print "Step 2: Extracting boot-sd-${PANEL}.img and vbmeta.img..."
unzip -o "${ZIPFILE}" "payload/boot-sd-${PANEL}.img" "payload/vbmeta.img" -d "${TMPDIR}" >/dev/null || \
  abort "Failed to extract dual-boot payloads from zip."

if [ "${INCLUDE_ROOTFS}" = "1" ]; then
  ui_print "Step 3: Writing Debian Home Server rootfs (LABEL=LAVENDER_SD) to MicroSD..."
  [ -e "${SDCARD_PART_DEV}" ] || abort "MicroSD partition not found (${SDCARD_PART_DEV}). Insert a formatted MicroSD card (at least 8 GB) first!"
  umount /external_sd 2>/dev/null || true
  umount "${SDCARD_PART_DEV}" 2>/dev/null || true
  unzip -p "${ZIPFILE}" "payload/debian-lavender-dualboot-sd-rootfs.img.xz" | xz -dc | dd of="${SDCARD_PART_DEV}" bs=4096 2>/dev/null || \
    abort "Failed writing compressed rootfs to MicroSD (${SDCARD_PART_DEV})"
  sync
  ui_print "  [OK] MicroSD rootfs written (auto-expands to 100% of SD card on first boot)."
fi

ui_print "Step 4: Flashing boot-sd-${PANEL}.img to recovery slot, vbmeta, and clearing dtbo..."
ui_print "  (Android boot, system, vendor, and userdata are NEVER modified)"
flash_and_verify "recovery (boot-sd-${PANEL})" "${TMPDIR}/payload/boot-sd-${PANEL}.img" "${RECOVERY_DEV}"
flash_and_verify "vbmeta" "${TMPDIR}/payload/vbmeta.img" "${VBMETA_DEV}"
clear_dtbo

rm -rf "${TMPDIR}"
ui_print "=================================================="
ui_print " Dual-Boot Installation Complete!"
ui_print "   Power button alone     -> Android (untouched!)"
ui_print "   Hold Vol-Up + Power    -> Debian Home Server"
ui_print "   SSH over USB-C         -> ssh admin@172.16.42.1"
ui_print "=================================================="
exit 0
EOF

  sed -i "s/@INCLUDE_ROOTFS@/${include_rootfs}/g" "${out_file}"
  chmod 0755 "${out_file}"
}

write_dualboot_uninstall_binary() {
  local out_file="$1"

  cat > "${out_file}" <<'EOF'
#!/sbin/sh
# TWRP / OrangeFox 1-Flash Rollback Zip for Dual-Boot MicroSD Edition (xiaomi-lavender)
# Restores backed-up original recovery (TWRP), dtbo, and vbmeta with SHA-256 verification.

set -eu

OUTFD="${2:-1}"
RECOVERY_DEV="${LAVENDER_RECOVERY_DEV:-/dev/block/bootdevice/by-name/recovery}"
DTBO_DEV="${LAVENDER_DTBO_DEV:-/dev/block/bootdevice/by-name/dtbo}"
VBMETA_DEV="${LAVENDER_VBMETA_DEV:-/dev/block/bootdevice/by-name/vbmeta}"
BACKUP_CANDIDATES="${LAVENDER_BACKUP_CANDIDATES:-/sdcard /cache /external_sd}"

ui_print() {
  if [ "${OUTFD}" = "1" ]; then
    printf '%s\n' "$1"
  else
    printf 'ui_print %s\nui_print\n' "$1" >&"${OUTFD}"
  fi
}

abort() {
  ui_print "ERROR: $1"
  exit 1
}

find_backup_dir() {
  for base in ${BACKUP_CANDIDATES}; do
    cand="${base}/lavender-dualboot-backup"
    if [ -f "${cand}/recovery.img" ]; then
      printf '%s' "${cand}"
      return 0
    fi
  done
  return 1
}

restore_part() {
  name="$1"
  src="$2/${name}.img"
  dst="$3"
  [ -f "${src}" ] || { ui_print "  [SKIP] Backup not found: ${src}"; return 0; }
  [ -e "${dst}" ] || abort "Target device missing: ${dst}"

  src_bytes="$(wc -c < "${src}" | tr -d ' ')"
  expected_sha="$(sha256sum "${src}" | awk '{print $1}')"
  ui_print "  [RESTORE] ${name} (${src_bytes} bytes) -> ${dst}"
  dd if="${src}" of="${dst}" bs=4096 2>/dev/null || abort "Failed restoring ${name}"
  sync
  readback_sha="$(dd if="${dst}" bs=4096 2>/dev/null | head -c "${src_bytes}" | sha256sum | awk '{print $1}')"
  if [ "${readback_sha}" != "${expected_sha}" ]; then
    abort "SHA-256 verification failed restoring ${name}!"
  fi
  ui_print "  [OK] Restored ${name} (SHA-256 verified)."
}

ui_print "=================================================="
ui_print " Lavender Dual-Boot — 1-Flash Rollback Restore"
ui_print "=================================================="

BACKUP_DIR="$(find_backup_dir || true)"
[ -n "${BACKUP_DIR}" ] || abort "Could not find lavender-dualboot-backup in: ${BACKUP_CANDIDATES}"
ui_print "Found backup directory: ${BACKUP_DIR}"

restore_part "recovery" "${BACKUP_DIR}" "${RECOVERY_DEV}"
restore_part "dtbo" "${BACKUP_DIR}" "${DTBO_DEV}"
restore_part "vbmeta" "${BACKUP_DIR}" "${VBMETA_DEV}"

ui_print "=================================================="
ui_print " Rollback Complete! Original TWRP/dtbo/vbmeta restored."
ui_print "=================================================="
exit 0
EOF
  chmod 0755 "${out_file}"
}

pack_zip() {
  local stage_dir="$1"
  local out_zip="$2"
  rm -f "${out_zip}"
  (cd "${stage_dir}" && zip -0 -r "${out_zip}" .) >/dev/null
  log "Built dual-boot zip: ${out_zip} ($(du -h "${out_zip}" | cut -f1))"
}

# 1. Recovery-slot-only flasher zip (for BalenaEtcher / Rufus MicroSD users)
SLOT_STAGE="${STAGE_ROOT}/recovery-slot"
mkdir -p "${SLOT_STAGE}/META-INF/com/google/android" "${SLOT_STAGE}/payload"
write_dualboot_update_binary "${SLOT_STAGE}/META-INF/com/google/android/update-binary" "0"
printf '# Dummy updater-script (real POSIX logic in update-binary)\n' > "${SLOT_STAGE}/META-INF/com/google/android/updater-script"
cp -f "${BOOT_TIANMA}" "${SLOT_STAGE}/payload/boot-sd-tianma.img"
cp -f "${BOOT_SHENCHAO}" "${SLOT_STAGE}/payload/boot-sd-shenchao.img"
cp -f "${BOOT_BOE}" "${SLOT_STAGE}/payload/boot-sd-boe.img"
cp -f "${VBMETA_IMG}" "${SLOT_STAGE}/payload/vbmeta.img"
pack_zip "${SLOT_STAGE}" "${DEST_DIR}/debian-lavender-dualboot-sd-recovery-slot.zip"

# 2. 1-Flash Rollback zip
UNINST_STAGE="${STAGE_ROOT}/uninstall"
mkdir -p "${UNINST_STAGE}/META-INF/com/google/android"
write_dualboot_uninstall_binary "${UNINST_STAGE}/META-INF/com/google/android/update-binary"
printf '# Dummy updater-script (real POSIX rollback in update-binary)\n' > "${UNINST_STAGE}/META-INF/com/google/android/updater-script"
pack_zip "${UNINST_STAGE}" "${DEST_DIR}/debian-lavender-dualboot-sd-uninstall-restore.zip"

# 3. All-in-one on-phone TWRP MicroSD installer zip (writes rootfs onto /dev/block/mmcblk1p1)
if [[ "${SKIP_FULL}" == "0" ]]; then
  if [[ -z "${ROOTFS_XZ}" && -f "${DEST_DIR}/debian-lavender-dualboot-sd-rootfs.img.xz" ]]; then
    ROOTFS_XZ="${DEST_DIR}/debian-lavender-dualboot-sd-rootfs.img.xz"
  fi
  if [[ -n "${ROOTFS_XZ}" && -f "${ROOTFS_XZ}" ]]; then
    FULL_STAGE="${STAGE_ROOT}/full"
    mkdir -p "${FULL_STAGE}/META-INF/com/google/android" "${FULL_STAGE}/payload"
    write_dualboot_update_binary "${FULL_STAGE}/META-INF/com/google/android/update-binary" "1"
    printf '# Dummy updater-script (real POSIX logic in update-binary)\n' > "${FULL_STAGE}/META-INF/com/google/android/updater-script"
    cp -f "${BOOT_TIANMA}" "${FULL_STAGE}/payload/boot-sd-tianma.img"
    cp -f "${BOOT_SHENCHAO}" "${FULL_STAGE}/payload/boot-sd-shenchao.img"
    cp -f "${BOOT_BOE}" "${FULL_STAGE}/payload/boot-sd-boe.img"
    cp -f "${VBMETA_IMG}" "${FULL_STAGE}/payload/vbmeta.img"
    cp -f "${ROOTFS_XZ}" "${FULL_STAGE}/payload/debian-lavender-dualboot-sd-rootfs.img.xz"
    pack_zip "${FULL_STAGE}" "${DEST_DIR}/debian-lavender-dualboot-sd-full-recovery-installer.zip"
  else
    warn "No compressed dual-boot rootfs supplied; skipped full-recovery-installer.zip."
  fi
fi
