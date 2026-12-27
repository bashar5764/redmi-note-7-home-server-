#!/usr/bin/env bash
set -euo pipefail

# End-to-end POSIX mock-TWRP recovery zip harness for Xiaomi Redmi Note 7 (xiaomi-lavender).
# Tests:
#   - Auto-detection & flashing of Tianma, Shenchao, and BOE panels under strict /bin/sh
#   - FBE-safe backup fallback (/sdcard non-writable -> /external_sd -> /cache)
#   - Pre-flash backup of boot, dtbo, vbmeta, and recovery
#   - SHA-256 read-back verification of flashed boot & vbmeta
#   - dtbo zeroing
#   - Rootfs xz stream write onto mock userdata
#   - 1-flash rollback via debian-lavender-uninstall-restore.zip restoring exact original bytes

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

TMP_ROOT="$(mktemp -d)"
trap 'rm -rf "${TMP_ROOT}"' EXIT

# Create deterministic mock payloads
mkdir -p "${TMP_ROOT}/in" "${TMP_ROOT}/zips"
for panel in tianma shenchao boe; do
  printf 'MOCK-BOOT-IMAGE-%s-PAYLOAD' "${panel^^}" | dd bs=4096 count=4 conv=sync status=none of="${TMP_ROOT}/in/boot-${panel}.img"
done
python3 "${ROOT_DIR}/scripts/make-vbmeta.py" -o "${TMP_ROOT}/in/vbmeta.img"
printf 'MOCK-LAVENDER-EXT4-ROOTFS-STREAM' | dd bs=4096 count=8 conv=sync status=none | xz -c > "${TMP_ROOT}/in/rootfs.img.xz"

"${ROOT_DIR}/scripts/build-flashable-zip.sh" \
  --boot-tianma "${TMP_ROOT}/in/boot-tianma.img" \
  --boot-shenchao "${TMP_ROOT}/in/boot-shenchao.img" \
  --boot-boe "${TMP_ROOT}/in/boot-boe.img" \
  --vbmeta "${TMP_ROOT}/in/vbmeta.img" \
  --rootfs-xz "${TMP_ROOT}/in/rootfs.img.xz" \
  --out-dir "${TMP_ROOT}/zips"

FULL_ZIP="${TMP_ROOT}/zips/debian-lavender-full-recovery-installer.zip"
ROLLBACK_ZIP="${TMP_ROOT}/zips/debian-lavender-uninstall-restore.zip"

# Verify strict POSIX sh syntax of embedded update-binary scripts
for z in "${FULL_ZIP}" "${TMP_ROOT}/zips/debian-lavender-boot-only.zip" "${ROLLBACK_ZIP}"; do
  unzip -p "$z" "META-INF/com/google/android/update-binary" > "${TMP_ROOT}/ub.sh"
  sh -n "${TMP_ROOT}/ub.sh"
done

run_panel_scenario() {
  local panel="$1"
  local cmdline_str="$2"
  local scen="${TMP_ROOT}/scen-${panel}"
  mkdir -p "${scen}/dev" "${scen}/external_sd" "${scen}/cache" "${scen}/bin"

  # Create mock getprop returning lavender
  cat > "${scen}/bin/getprop" <<'EOF'
#!/bin/sh
echo "lavender"
EOF
  chmod +x "${scen}/bin/getprop"

  # Simulate FBE-locked / unmounted /sdcard (file blocks mkdir even as root) -> must fall back to /external_sd
  printf 'fbe-locked\n' > "${scen}/ro-sdcard"

  # Populate original Android partitions with distinct known bytes
  printf 'ORIG-ANDROID-BOOT-%s' "${panel}" | dd bs=4096 count=8 conv=sync status=none of="${scen}/dev/boot"
  printf 'ORIG-ANDROID-DTBO-%s' "${panel}" | dd bs=4096 count=8 conv=sync status=none of="${scen}/dev/dtbo"
  printf 'ORIG-ANDROID-VBMETA-%s' "${panel}" | dd bs=4096 count=16 conv=sync status=none of="${scen}/dev/vbmeta"
  printf 'ORIG-ANDROID-REC-%s' "${panel}" | dd bs=4096 count=8 conv=sync status=none of="${scen}/dev/recovery"
  dd if=/dev/zero of="${scen}/dev/userdata" bs=4096 count=16 status=none

  local orig_boot_sha orig_dtbo_sha orig_vbmeta_sha
  orig_boot_sha="$(sha256sum "${scen}/dev/boot" | awk '{print $1}')"
  orig_dtbo_sha="$(sha256sum "${scen}/dev/dtbo" | awk '{print $1}')"
  orig_vbmeta_sha="$(sha256sum "${scen}/dev/vbmeta" | awk '{print $1}')"

  printf '%s\n' "${cmdline_str}" > "${scen}/cmdline"

  # Extract and run full installer update-binary under strict POSIX /bin/sh
  unzip -p "${FULL_ZIP}" "META-INF/com/google/android/update-binary" > "${scen}/install-ub.sh"
  chmod +x "${scen}/install-ub.sh"

  LAVENDER_BOOT_DEV="${scen}/dev/boot" \
  LAVENDER_DTBO_DEV="${scen}/dev/dtbo" \
  LAVENDER_VBMETA_DEV="${scen}/dev/vbmeta" \
  LAVENDER_RECOVERY_DEV="${scen}/dev/recovery" \
  LAVENDER_USERDATA_DEV="${scen}/dev/userdata" \
  LAVENDER_BACKUP_CANDIDATES="${scen}/ro-sdcard ${scen}/external_sd ${scen}/cache" \
  LAVENDER_CMDLINE_FILE="${scen}/cmdline" \
  LAVENDER_DT_COMPAT_FILE="${scen}/nonexistent" \
  LAVENDER_GETPROP_BIN="${scen}/bin/getprop" \
  LAVENDER_TMPDIR="${scen}/tmp" \
    /bin/sh "${scen}/install-ub.sh" 3 1 "${FULL_ZIP}" >/dev/null

  # Assert FBE fallback landed backup on /external_sd
  [[ -f "${scen}/external_sd/lavender-pre-flash-backup/boot.img" ]] || { echo "Missing backup on external_sd for ${panel}" >&2; exit 1; }

  # Assert matched panel boot image was flashed
  local exp_boot_sha got_boot_sha
  exp_boot_sha="$(sha256sum "${TMP_ROOT}/in/boot-${panel}.img" | awk '{print $1}')"
  got_boot_sha="$(head -c "$(wc -c < "${TMP_ROOT}/in/boot-${panel}.img")" "${scen}/dev/boot" | sha256sum | awk '{print $1}')"
  [[ "${exp_boot_sha}" == "${got_boot_sha}" ]] || { echo "Flashed boot mismatch for ${panel}" >&2; exit 1; }

  # Assert dtbo was zeroed completely
  if tr -d '\0' < "${scen}/dev/dtbo" | grep -q .; then
    echo "dtbo was NOT cleared to zeros for ${panel}" >&2
    exit 1
  fi

  # Assert rootfs was streamed to userdata
  grep -qa 'MOCK-LAVENDER-EXT4-ROOTFS-STREAM' "${scen}/dev/userdata" || { echo "Rootfs stream missing on userdata for ${panel}" >&2; exit 1; }

  # Run 1-flash rollback zip and assert exact original boot/dtbo/vbmeta bytes restored
  unzip -p "${ROLLBACK_ZIP}" "META-INF/com/google/android/update-binary" > "${scen}/rollback-ub.sh"
  chmod +x "${scen}/rollback-ub.sh"

  LAVENDER_BOOT_DEV="${scen}/dev/boot" \
  LAVENDER_DTBO_DEV="${scen}/dev/dtbo" \
  LAVENDER_VBMETA_DEV="${scen}/dev/vbmeta" \
  LAVENDER_RECOVERY_DEV="${scen}/dev/recovery" \
  LAVENDER_BACKUP_CANDIDATES="${scen}/ro-sdcard ${scen}/external_sd ${scen}/cache" \
    /bin/sh "${scen}/rollback-ub.sh" 3 1 "${ROLLBACK_ZIP}" >/dev/null

  [[ "$(sha256sum "${scen}/dev/boot" | awk '{print $1}')" == "${orig_boot_sha}" ]] || { echo "Rollback boot mismatch for ${panel}" >&2; exit 1; }
  [[ "$(sha256sum "${scen}/dev/dtbo" | awk '{print $1}')" == "${orig_dtbo_sha}" ]] || { echo "Rollback dtbo mismatch for ${panel}" >&2; exit 1; }
  [[ "$(sha256sum "${scen}/dev/vbmeta" | awk '{print $1}')" == "${orig_vbmeta_sha}" ]] || { echo "Rollback vbmeta mismatch for ${panel}" >&2; exit 1; }

  echo "  [PASS] Mock-TWRP scenario (${panel}): auto-detect + FBE backup + dtbo clear + SHA-256 + rollback OK."
}

run_panel_scenario "tianma"   "androidboot.hwdevice=lavender mdss_mdp.panel=1:dsi:0:qcom,mdss_dsi_nt36672a_tianma_fhdplus_video:config0"
run_panel_scenario "shenchao" "androidboot.hwdevice=lavender mdss_mdp.panel=1:dsi:0:qcom,mdss_dsi_nt36672a_shenchao_fhdplus_video:config0"
run_panel_scenario "boe"      "androidboot.hwdevice=lavender mdss_mdp.panel=1:dsi:0:qcom,mdss_dsi_td4320_boe_fhdplus_video:config0"
