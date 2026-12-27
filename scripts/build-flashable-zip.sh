#!/usr/bin/env bash
set -euo pipefail

# Builds TWRP / OrangeFox POSIX flashable recovery zips for Xiaomi Redmi Note 7 (xiaomi-lavender):
#   1. debian-lavender-full-recovery-installer.zip  (all-in-one boot + vbmeta + dtbo clear + rootfs)
#   2. debian-lavender-boot-only.zip                (kernel/boot/vbmeta/dtbo updater; preserves userdata)
#   3. debian-lavender-uninstall-restore.zip        (1-flash rollback restoring backed-up boot/dtbo/vbmeta/recovery)

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

require_cmd python3
require_cmd zip
require_cmd unzip
require_cmd sha256sum

BOOT_TIANMA="${OUT_DIR}/boot-tianma.img"
BOOT_SHENCHAO="${OUT_DIR}/boot-shenchao.img"
BOOT_BOE="${OUT_DIR}/boot-boe.img"
VBMETA_IMG="${OUT_DIR}/vbmeta.img"
ROOTFS_XZ=""
DEST_DIR="${OUT_DIR}/release"
SKIP_FULL=0

usage() {
  cat <<'EOF'
Usage: scripts/build-flashable-zip.sh [options]
  --boot-tianma <path>    Path to boot-tianma.img (default: out/boot-tianma.img)
  --boot-shenchao <path>  Path to boot-shenchao.img (default: out/boot-shenchao.img)
  --boot-boe <path>       Path to boot-boe.img (default: out/boot-boe.img)
  --vbmeta <path>         Path to vbmeta.img (default: out/vbmeta.img)
  --rootfs-xz <path>      Path to compressed rootfs .img.xz (for full installer zip)
  --out-dir <dir>         Output directory (default: out/release)
  --boot-only             Only build boot-only and uninstall-restore zips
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
    --boot-only) SKIP_FULL=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "Unknown argument: $1" ;;
  esac
done

[[ -f "${BOOT_TIANMA}" ]] || die "Missing Tianma boot image: ${BOOT_TIANMA}"
[[ -f "${BOOT_SHENCHAO}" ]] || die "Missing Shenchao boot image: ${BOOT_SHENCHAO}"
[[ -f "${BOOT_BOE}" ]] || die "Missing BOE boot image: ${BOOT_BOE}"
[[ -f "${VBMETA_IMG}" ]] || die "Missing vbmeta image: ${VBMETA_IMG}"

mkdir -p "${DEST_DIR}"
STAGE_ROOT="$(mktemp -d)"
trap 'rm -rf "${STAGE_ROOT}"' EXIT

write_installer_update_binary() {
  local out_file="$1"
  local include_rootfs="$2"

  cat > "${out_file}" <<'EOF'
#!/sbin/sh
# TWRP / OrangeFox POSIX Flashable Installer for Xiaomi Redmi Note 7 (xiaomi-lavender)
# Strictly POSIX sh (BusyBox ash compatible — no bashisms).
# Invocation: update-binary <RECOVERY_API_VERSION> <OUTFD> <ZIPFILE>

set -eu

OUTFD="${2:-1}"
ZIPFILE="${3:-}"
INCLUDE_ROOTFS="@INCLUDE_ROOTFS@"

BOOT_DEV="${LAVENDER_BOOT_DEV:-/dev/block/bootdevice/by-name/boot}"
DTBO_DEV="${LAVENDER_DTBO_DEV:-/dev/block/bootdevice/by-name/dtbo}"
VBMETA_DEV="${LAVENDER_VBMETA_DEV:-/dev/block/bootdevice/by-name/vbmeta}"
RECOVERY_DEV="${LAVENDER_RECOVERY_DEV:-/dev/block/bootdevice/by-name/recovery}"
USERDATA_DEV="${LAVENDER_USERDATA_DEV:-/dev/block/bootdevice/by-name/userdata}"
BACKUP_CANDIDATES="${LAVENDER_BACKUP_CANDIDATES:-/sdcard /external_sd /cache}"
CMDLINE_FILE="${LAVENDER_CMDLINE_FILE:-/proc/cmdline}"
DT_COMPAT_FILE="${LAVENDER_DT_COMPAT_FILE:-/proc/device-tree/compatible}"
GETPROP_BIN="${LAVENDER_GETPROP_BIN:-getprop}"
TMPDIR="${LAVENDER_TMPDIR:-/tmp/lavender-installer}"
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
    [ -d "${base}" ] || continue
    cand="${base}/lavender-pre-flash-backup"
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
  ui_print "  [CLEAR] Zeroing dtbo (${DTBO_DEV}) so ABL skips Android overlay..."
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
ui_print " Xiaomi Redmi Note 7 (lavender) Home Server OS"
ui_print " Debian 13 (Trixie) arm64 + sdm660-7.3.y Mainline"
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
ui_print "FBE-safe backup directory: ${BACKUP_DIR}"

ui_print "Step 1: Backing up original boot, dtbo, vbmeta, and recovery..."
backup_partition "boot" "${BOOT_DEV}" "${BACKUP_DIR}"
backup_partition "dtbo" "${DTBO_DEV}" "${BACKUP_DIR}"
backup_partition "vbmeta" "${VBMETA_DEV}" "${BACKUP_DIR}"
backup_partition "recovery" "${RECOVERY_DEV}" "${BACKUP_DIR}"

ui_print "Step 2: Extracting boot-${PANEL}.img and vbmeta.img..."
unzip -o "${ZIPFILE}" "payload/boot-${PANEL}.img" "payload/vbmeta.img" -d "${TMPDIR}" >/dev/null || \
  abort "Failed to extract boot/vbmeta payloads from zip."

ui_print "Step 3: Flashing boot, vbmeta, and clearing dtbo..."
flash_and_verify "boot-${PANEL}" "${TMPDIR}/payload/boot-${PANEL}.img" "${BOOT_DEV}"
flash_and_verify "vbmeta" "${TMPDIR}/payload/vbmeta.img" "${VBMETA_DEV}"
clear_dtbo

if [ "${INCLUDE_ROOTFS}" = "1" ]; then
  ui_print "Step 4: Flashing Debian Home Server rootfs onto userdata..."
  ui_print "  (Qualcomm modem/bluetooth/dsp/persist partitions remain UNTOUCHED)"
  [ -e "${USERDATA_DEV}" ] || abort "userdata partition missing: ${USERDATA_DEV}"
  unzip -p "${ZIPFILE}" "payload/debian-lavender-server-rootfs.img.xz" | xz -dc | dd of="${USERDATA_DEV}" bs=4096 2>/dev/null || \
    abort "Failed streaming compressed rootfs to ${USERDATA_DEV}"
  sync
  ui_print "  [OK] Rootfs flashed onto userdata (auto-expands on first boot)."
fi

rm -rf "${TMPDIR}"
ui_print "=================================================="
ui_print " Installation Complete!"
ui_print " Reboot system, connect USB-C, and run:"
ui_print "   ssh admin@172.16.42.1  (password: lavender)"
ui_print "   sudo lavender-setup"
ui_print "=================================================="
exit 0
EOF

  sed -i "s/@INCLUDE_ROOTFS@/${include_rootfs}/g" "${out_file}"
  chmod 0755 "${out_file}"
}

write_uninstall_update_binary() {
  local out_file="$1"

  cat > "${out_file}" <<'EOF'
#!/sbin/sh
# TWRP / OrangeFox 1-Flash Rollback Zip for Xiaomi Redmi Note 7 (xiaomi-lavender)
# Restores pre-flash backups of boot, dtbo, vbmeta, and recovery with SHA-256 verification.

set -eu

OUTFD="${2:-1}"
BOOT_DEV="${LAVENDER_BOOT_DEV:-/dev/block/bootdevice/by-name/boot}"
DTBO_DEV="${LAVENDER_DTBO_DEV:-/dev/block/bootdevice/by-name/dtbo}"
VBMETA_DEV="${LAVENDER_VBMETA_DEV:-/dev/block/bootdevice/by-name/vbmeta}"
RECOVERY_DEV="${LAVENDER_RECOVERY_DEV:-/dev/block/bootdevice/by-name/recovery}"
BACKUP_CANDIDATES="${LAVENDER_BACKUP_CANDIDATES:-/sdcard /external_sd /cache}"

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
    cand="${base}/lavender-pre-flash-backup"
    if [ -f "${cand}/boot.img" ]; then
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
ui_print " Lavender Home Server — 1-Flash Rollback Restore"
ui_print "=================================================="

BACKUP_DIR="$(find_backup_dir || true)"
[ -n "${BACKUP_DIR}" ] || abort "Could not find lavender-pre-flash-backup in: ${BACKUP_CANDIDATES}"
ui_print "Found backup directory: ${BACKUP_DIR}"

restore_part "boot" "${BACKUP_DIR}" "${BOOT_DEV}"
restore_part "dtbo" "${BACKUP_DIR}" "${DTBO_DEV}"
restore_part "vbmeta" "${BACKUP_DIR}" "${VBMETA_DEV}"
restore_part "recovery" "${BACKUP_DIR}" "${RECOVERY_DEV}"

ui_print "=================================================="
ui_print " Rollback Complete! Original partitions restored."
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
  log "Built recovery zip: ${out_zip} ($(du -h "${out_zip}" | cut -f1))"
}

# 1. Boot-only updater zip
BOOT_STAGE="${STAGE_ROOT}/boot-only"
mkdir -p "${BOOT_STAGE}/META-INF/com/google/android" "${BOOT_STAGE}/payload"
write_installer_update_binary "${BOOT_STAGE}/META-INF/com/google/android/update-binary" "0"
printf '# Dummy updater-script (real POSIX logic in update-binary)\n' > "${BOOT_STAGE}/META-INF/com/google/android/updater-script"
cp -f "${BOOT_TIANMA}" "${BOOT_STAGE}/payload/boot-tianma.img"
cp -f "${BOOT_SHENCHAO}" "${BOOT_STAGE}/payload/boot-shenchao.img"
cp -f "${BOOT_BOE}" "${BOOT_STAGE}/payload/boot-boe.img"
cp -f "${VBMETA_IMG}" "${BOOT_STAGE}/payload/vbmeta.img"
pack_zip "${BOOT_STAGE}" "${DEST_DIR}/debian-lavender-boot-only.zip"

# 2. 1-Flash Rollback zip
UNINST_STAGE="${STAGE_ROOT}/uninstall"
mkdir -p "${UNINST_STAGE}/META-INF/com/google/android"
write_uninstall_update_binary "${UNINST_STAGE}/META-INF/com/google/android/update-binary"
printf '# Dummy updater-script (real POSIX rollback in update-binary)\n' > "${UNINST_STAGE}/META-INF/com/google/android/updater-script"
pack_zip "${UNINST_STAGE}" "${DEST_DIR}/debian-lavender-uninstall-restore.zip"

# 3. Full all-in-one recovery installer zip (if rootfs.img.xz supplied)
if [[ "${SKIP_FULL}" == "0" ]]; then
  if [[ -z "${ROOTFS_XZ}" && -f "${DEST_DIR}/debian-lavender-server-rootfs.img.xz" ]]; then
    ROOTFS_XZ="${DEST_DIR}/debian-lavender-server-rootfs.img.xz"
  fi
  if [[ -n "${ROOTFS_XZ}" && -f "${ROOTFS_XZ}" ]]; then
    FULL_STAGE="${STAGE_ROOT}/full"
    mkdir -p "${FULL_STAGE}/META-INF/com/google/android" "${FULL_STAGE}/payload"
    write_installer_update_binary "${FULL_STAGE}/META-INF/com/google/android/update-binary" "1"
    printf '# Dummy updater-script (real POSIX logic in update-binary)\n' > "${FULL_STAGE}/META-INF/com/google/android/updater-script"
    cp -f "${BOOT_TIANMA}" "${FULL_STAGE}/payload/boot-tianma.img"
    cp -f "${BOOT_SHENCHAO}" "${FULL_STAGE}/payload/boot-shenchao.img"
    cp -f "${BOOT_BOE}" "${FULL_STAGE}/payload/boot-boe.img"
    cp -f "${VBMETA_IMG}" "${FULL_STAGE}/payload/vbmeta.img"
    cp -f "${ROOTFS_XZ}" "${FULL_STAGE}/payload/debian-lavender-server-rootfs.img.xz"
    pack_zip "${FULL_STAGE}" "${DEST_DIR}/debian-lavender-full-recovery-installer.zip"
  else
    warn "No compressed rootfs supplied; skipped full-recovery-installer.zip."
  fi
fi
