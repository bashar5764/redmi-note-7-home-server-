#!/usr/bin/env bash
set -euo pipefail

# Builds complete ready-to-flash GitHub Release bundles with SHA256SUMS for either edition:
#   EDITION=emmc         -> out/release/
#   EDITION=dualboot-sd  -> out/release-dualboot-sd/ (includes BalenaEtcher/Rufus full-disk
#                           .img.xz + on-phone TWRP all-in-one zip + recovery-slot zip + rollback)

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

require_cmd xz
require_cmd sha256sum

ROOTFS_RAW="${OUT_ROOTFS_IMG}"
[[ -f "${ROOTFS_RAW}" ]] || die "Rootfs image not found: ${ROOTFS_RAW}"
for panel in ${PANELS}; do
  [[ -f "${OUT_DIR}/${BOOT_PREFIX}-${panel}.img" ]] || die "Boot image missing: ${OUT_DIR}/${BOOT_PREFIX}-${panel}.img"
done
[[ -f "${OUT_DIR}/vbmeta.img" ]] || die "vbmeta.img missing: ${OUT_DIR}/vbmeta.img"

mkdir -p "${RELEASE_DIR}"

for panel in ${PANELS}; do
  cp -f "${OUT_DIR}/${BOOT_PREFIX}-${panel}.img" "${RELEASE_DIR}/${BOOT_PREFIX}-${panel}.img"
done
cp -f "${OUT_DIR}/vbmeta.img" "${RELEASE_DIR}/vbmeta.img"

if [[ "${EDITION}" == "dualboot-sd" ]]; then
  ROOTFS_XZ="${RELEASE_DIR}/debian-lavender-dualboot-sd-rootfs.img.xz"
  SDCARD_XZ="${RELEASE_DIR}/debian-lavender-dualboot-sd-sdcard.img.xz"

  log "Compressing raw dual-boot rootfs -> ${ROOTFS_XZ} (xz -T0 -6)..."
  xz -T0 -6 -c "${ROOTFS_RAW}" > "${ROOTFS_XZ}"

  log "Building BalenaEtcher/Rufus full-disk MBR MicroSD image..."
  "${SCRIPT_DIR}/build-sdcard-img.sh" "${ROOTFS_RAW}" "${OUT_SDCARD_IMG}"

  log "Compressing full-disk MicroSD image -> ${SDCARD_XZ} (xz -T0 -6)..."
  xz -T0 -6 -c "${OUT_SDCARD_IMG}" > "${SDCARD_XZ}"

  log "Building Dual-Boot TWRP/OrangeFox flashable zips..."
  "${SCRIPT_DIR}/build-dualboot-zips.sh" \
    --rootfs-xz "${ROOTFS_XZ}" \
    --out-dir "${RELEASE_DIR}"

  # Keep release clean & focused: remove raw intermediate rootfs.img.xz from final release dir
  # (full-disk sdcard.img.xz is for BalenaEtcher/Rufus; full-recovery-installer.zip embeds rootfs.img.xz for TWRP!)
  rm -f "${ROOTFS_XZ}"

  log "Generating Dual-Boot SHA256SUMS..."
  (
    cd "${RELEASE_DIR}"
    rm -f SHA256SUMS
    sha256sum \
      boot-sd-tianma.img \
      boot-sd-shenchao.img \
      boot-sd-boe.img \
      vbmeta.img \
      debian-lavender-dualboot-sd-sdcard.img.xz \
      debian-lavender-dualboot-sd-full-recovery-installer.zip \
      debian-lavender-dualboot-sd-recovery-slot.zip \
      debian-lavender-dualboot-sd-uninstall-restore.zip \
      > SHA256SUMS
  )
else
  ROOTFS_XZ="${RELEASE_DIR}/debian-lavender-server-rootfs.img.xz"

  log "Compressing ${ROOTFS_RAW} -> ${ROOTFS_XZ} (xz -T0 -6)..."
  xz -T0 -6 -c "${ROOTFS_RAW}" > "${ROOTFS_XZ}"

  log "Building Dedicated eMMC TWRP/OrangeFox flashable zips..."
  "${SCRIPT_DIR}/build-flashable-zip.sh" \
    --rootfs-xz "${ROOTFS_XZ}" \
    --out-dir "${RELEASE_DIR}"

  log "Generating Dedicated eMMC SHA256SUMS..."
  (
    cd "${RELEASE_DIR}"
    rm -f SHA256SUMS
    sha256sum \
      boot-tianma.img \
      boot-shenchao.img \
      boot-boe.img \
      vbmeta.img \
      debian-lavender-server-rootfs.img.xz \
      debian-lavender-full-recovery-installer.zip \
      debian-lavender-boot-only.zip \
      debian-lavender-uninstall-restore.zip \
      > SHA256SUMS
  )
fi

log "Release bundle (${EDITION}) ready in ${RELEASE_DIR}:"
ls -lh "${RELEASE_DIR}"
