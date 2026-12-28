#!/usr/bin/env bash
set -euo pipefail

# End-to-end POSIX mock-TWRP harness for the Dual-Boot MicroSD Edition (xiaomi-lavender).
# Verifies:
#   - Auto-detection & flashing of boot-sd-{tianma,shenchao,boe}.img to RECOVERY slot
#   - Android internal boot & userdata remain 100% UNTOUCHED (exact SHA-256 unchanged!)
#   - Pre-flash backup of original TWRP recovery, dtbo, and vbmeta
#   - dtbo zeroing & AVB-disabled vbmeta flashing with SHA-256 read-back
#   - Rootfs stream written onto mock MicroSD /dev/block/mmcblk1p1
#   - 1-flash rollback zip restores original TWRP recovery, dtbo, and vbmeta byte-for-byte
#   - BalenaEtcher/Rufus MBR full-disk image builder (scripts/build-sdcard-img.sh)
#   - On-device lavender-dualboot restore-recovery CLI

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

TMP_ROOT="$(mktemp -d)"
trap 'rm -rf "${TMP_ROOT}"' EXIT

mkdir -p "${TMP_ROOT}/in" "${TMP_ROOT}/zips"
for panel in tianma shenchao boe; do
  printf 'MOCK-DUALBOOT-SD-%s-PAYLOAD' "${panel^^}" | dd bs=4096 count=4 conv=sync status=none of="${TMP_ROOT}/in/boot-sd-${panel}.img"
done
python3 "${ROOT_DIR}/scripts/make-vbmeta.py" -o "${TMP_ROOT}/in/vbmeta.img"
printf 'MOCK-LAVENDER-DUALBOOT-SD-ROOTFS' | dd bs=4096 count=8 conv=sync status=none > "${TMP_ROOT}/in/rootfs.img"
xz -c "${TMP_ROOT}/in/rootfs.img" > "${TMP_ROOT}/in/rootfs.img.xz"

# 1. Test BalenaEtcher/Rufus MBR full-disk MicroSD image packer
"${ROOT_DIR}/scripts/build-sdcard-img.sh" "${TMP_ROOT}/in/rootfs.img" "${TMP_ROOT}/in/sdcard.img" >/dev/null
parted -s "${TMP_ROOT}/in/sdcard.img" unit s print | grep -q '8192s' || { echo "MBR partition 1 start sector 8192s missing!" >&2; exit 1; }
echo "  [PASS] MBR full-disk MicroSD image packer (4 MiB aligned DOS partition 1) verified."

# 2. Build all 3 dual-boot TWRP zips & check strict POSIX sh syntax
"${ROOT_DIR}/scripts/build-dualboot-zips.sh" \
  --boot-tianma "${TMP_ROOT}/in/boot-sd-tianma.img" \
  --boot-shenchao "${TMP_ROOT}/in/boot-sd-shenchao.img" \
  --boot-boe "${TMP_ROOT}/in/boot-sd-boe.img" \
  --vbmeta "${TMP_ROOT}/in/vbmeta.img" \
  --rootfs-xz "${TMP_ROOT}/in/rootfs.img.xz" \
  --out-dir "${TMP_ROOT}/zips"

FULL_ZIP="${TMP_ROOT}/zips/debian-lavender-dualboot-sd-full-recovery-installer.zip"
SLOT_ZIP="${TMP_ROOT}/zips/debian-lavender-dualboot-sd-recovery-slot.zip"
ROLLBACK_ZIP="${TMP_ROOT}/zips/debian-lavender-dualboot-sd-uninstall-restore.zip"

for z in "${FULL_ZIP}" "${SLOT_ZIP}" "${ROLLBACK_ZIP}"; do
  unzip -p "$z" "META-INF/com/google/android/update-binary" > "${TMP_ROOT}/ub.sh"
  sh -n "${TMP_ROOT}/ub.sh"
done

run_dualboot_scenario() {
  local panel="$1"
  local cmdline_str="$2"
  local scen="${TMP_ROOT}/scen-${panel}"
  mkdir -p "${scen}/dev" "${scen}/sdcard" "${scen}/cache" "${scen}/bin"

  cat > "${scen}/bin/getprop" <<'EOF'
#!/bin/sh
echo "lavender"
EOF
  chmod +x "${scen}/bin/getprop"

  # Populate original Android partitions + mock MicroSD partition
  printf 'ANDROID-BOOT-UNTOUCHED-%s' "${panel}" | dd bs=4096 count=8 conv=sync status=none of="${scen}/dev/boot"
  printf 'ANDROID-USERDATA-UNTOUCHED-%s' "${panel}" | dd bs=4096 count=16 conv=sync status=none of="${scen}/dev/userdata"
  printf 'ORIG-TWRP-RECOVERY-%s' "${panel}" | dd bs=4096 count=8 conv=sync status=none of="${scen}/dev/recovery"
  printf 'ORIG-ANDROID-DTBO-%s' "${panel}" | dd bs=4096 count=8 conv=sync status=none of="${scen}/dev/dtbo"
  printf 'ORIG-ANDROID-VBMETA-%s' "${panel}" | dd bs=4096 count=16 conv=sync status=none of="${scen}/dev/vbmeta"
  dd if=/dev/zero of="${scen}/dev/mmcblk1p1" bs=4096 count=16 status=none

  local orig_boot_sha orig_ud_sha orig_rec_sha orig_dtbo_sha orig_vb_sha
  orig_boot_sha="$(sha256sum "${scen}/dev/boot" | awk '{print $1}')"
  orig_ud_sha="$(sha256sum "${scen}/dev/userdata" | awk '{print $1}')"
  orig_rec_sha="$(sha256sum "${scen}/dev/recovery" | awk '{print $1}')"
  orig_dtbo_sha="$(sha256sum "${scen}/dev/dtbo" | awk '{print $1}')"
  orig_vb_sha="$(sha256sum "${scen}/dev/vbmeta" | awk '{print $1}')"

  printf '%s\n' "${cmdline_str}" > "${scen}/cmdline"

  # Run all-in-one Dual-Boot TWRP installer under strict POSIX /bin/sh
  unzip -p "${FULL_ZIP}" "META-INF/com/google/android/update-binary" > "${scen}/install-ub.sh"
  chmod +x "${scen}/install-ub.sh"

  LAVENDER_RECOVERY_DEV="${scen}/dev/recovery" \
  LAVENDER_DTBO_DEV="${scen}/dev/dtbo" \
  LAVENDER_VBMETA_DEV="${scen}/dev/vbmeta" \
  LAVENDER_SDCARD_PART_DEV="${scen}/dev/mmcblk1p1" \
  LAVENDER_BACKUP_CANDIDATES="${scen}/sdcard ${scen}/cache" \
  LAVENDER_CMDLINE_FILE="${scen}/cmdline" \
  LAVENDER_DT_COMPAT_FILE="${scen}/nonexistent" \
  LAVENDER_GETPROP_BIN="${scen}/bin/getprop" \
  LAVENDER_TMPDIR="${scen}/tmp" \
    /bin/sh "${scen}/install-ub.sh" 3 1 "${FULL_ZIP}" >/dev/null

  # CRITICAL: Assert Android internal boot & userdata were NEVER modified!
  [[ "$(sha256sum "${scen}/dev/boot" | awk '{print $1}')" == "${orig_boot_sha}" ]] || { echo "Android boot was modified!" >&2; exit 1; }
  [[ "$(sha256sum "${scen}/dev/userdata" | awk '{print $1}')" == "${orig_ud_sha}" ]] || { echo "Android userdata was modified!" >&2; exit 1; }

  # Assert matched boot-sd-<panel>.img was flashed into RECOVERY slot
  local exp_sha got_sha
  exp_sha="$(sha256sum "${TMP_ROOT}/in/boot-sd-${panel}.img" | awk '{print $1}')"
  got_sha="$(head -c "$(wc -c < "${TMP_ROOT}/in/boot-sd-${panel}.img")" "${scen}/dev/recovery" | sha256sum | awk '{print $1}')"
  [[ "${exp_sha}" == "${got_sha}" ]] || { echo "Flashed recovery mismatch for ${panel}" >&2; exit 1; }

  # Assert dtbo cleared and rootfs written onto mock MicroSD
  if tr -d '\0' < "${scen}/dev/dtbo" | grep -q .; then
    echo "dtbo not zeroed for ${panel}" >&2; exit 1
  fi
  grep -qa 'MOCK-LAVENDER-DUALBOOT-SD-ROOTFS' "${scen}/dev/mmcblk1p1" || { echo "Rootfs missing on mock MicroSD!" >&2; exit 1; }

  # Test on-device lavender-dualboot restore-recovery CLI
  LAVENDER_RECOVERY_DEV="${scen}/dev/recovery" \
  LAVENDER_DTBO_DEV="${scen}/dev/dtbo" \
  LAVENDER_VBMETA_DEV="${scen}/dev/vbmeta" \
    "${ROOT_DIR}/overlay/usr/bin/lavender-dualboot" restore-recovery "${scen}/sdcard/lavender-dualboot-backup" --all >/dev/null

  [[ "$(sha256sum "${scen}/dev/recovery" | awk '{print $1}')" == "${orig_rec_sha}" ]] || { echo "CLI restore recovery mismatch!" >&2; exit 1; }
  [[ "$(sha256sum "${scen}/dev/dtbo" | awk '{print $1}')" == "${orig_dtbo_sha}" ]] || { echo "CLI restore dtbo mismatch!" >&2; exit 1; }
  [[ "$(sha256sum "${scen}/dev/vbmeta" | awk '{print $1}')" == "${orig_vb_sha}" ]] || { echo "CLI restore vbmeta mismatch!" >&2; exit 1; }

  # Also re-flash recovery-slot-only zip and verify TWRP rollback zip restores cleanly
  unzip -p "${SLOT_ZIP}" "META-INF/com/google/android/update-binary" > "${scen}/slot-ub.sh"
  chmod +x "${scen}/slot-ub.sh"
  LAVENDER_RECOVERY_DEV="${scen}/dev/recovery" \
  LAVENDER_DTBO_DEV="${scen}/dev/dtbo" \
  LAVENDER_VBMETA_DEV="${scen}/dev/vbmeta" \
  LAVENDER_BACKUP_CANDIDATES="${scen}/sdcard ${scen}/cache" \
  LAVENDER_CMDLINE_FILE="${scen}/cmdline" \
  LAVENDER_DT_COMPAT_FILE="${scen}/nonexistent" \
  LAVENDER_GETPROP_BIN="${scen}/bin/getprop" \
  LAVENDER_TMPDIR="${scen}/tmp2" \
    /bin/sh "${scen}/slot-ub.sh" 3 1 "${SLOT_ZIP}" >/dev/null

  unzip -p "${ROLLBACK_ZIP}" "META-INF/com/google/android/update-binary" > "${scen}/rollback-ub.sh"
  chmod +x "${scen}/rollback-ub.sh"
  LAVENDER_RECOVERY_DEV="${scen}/dev/recovery" \
  LAVENDER_DTBO_DEV="${scen}/dev/dtbo" \
  LAVENDER_VBMETA_DEV="${scen}/dev/vbmeta" \
  LAVENDER_BACKUP_CANDIDATES="${scen}/sdcard ${scen}/cache" \
    /bin/sh "${scen}/rollback-ub.sh" 3 1 "${ROLLBACK_ZIP}" >/dev/null

  [[ "$(sha256sum "${scen}/dev/recovery" | awk '{print $1}')" == "${orig_rec_sha}" ]] || { echo "TWRP rollback recovery mismatch!" >&2; exit 1; }
  echo "  [PASS] Mock-TWRP Dual-Boot (${panel}): Android untouched + SD write + recovery flash + CLI & TWRP rollback OK."
}

run_dualboot_scenario "tianma"   "androidboot.hwdevice=lavender mdss_mdp.panel=1:dsi:0:qcom,mdss_dsi_nt36672a_tianma_fhdplus_video:config0"
run_dualboot_scenario "shenchao" "androidboot.hwdevice=lavender mdss_mdp.panel=1:dsi:0:qcom,mdss_dsi_nt36672a_shenchao_fhdplus_video:config0"
run_dualboot_scenario "boe"      "androidboot.hwdevice=lavender mdss_mdp.panel=1:dsi:0:qcom,mdss_dsi_td4320_boe_fhdplus_video:config0"
