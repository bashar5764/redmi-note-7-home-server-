#!/usr/bin/env bash
set -euo pipefail

# Compresses the built Debian server rootfs image, builds TWRP/OrangeFox flashable
# recovery zips, stages standalone fastboot artifacts, and writes SHA256SUMS.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

require_cmd xz
require_cmd sha256sum

ROOTFS_RAW="${OUT_DIR}/debian-lavender-server.img"
RELEASE_DIR="${OUT_DIR}/release"
ROOTFS_XZ="${RELEASE_DIR}/debian-lavender-server-rootfs.img.xz"

[[ -f "${ROOTFS_RAW}" ]] || die "Rootfs image not found: ${ROOTFS_RAW}"
for panel in ${PANELS}; do
  [[ -f "${OUT_DIR}/boot-${panel}.img" ]] || die "Boot image missing: ${OUT_DIR}/boot-${panel}.img"
done
[[ -f "${OUT_DIR}/vbmeta.img" ]] || die "vbmeta.img missing: ${OUT_DIR}/vbmeta.img"

mkdir -p "${RELEASE_DIR}"

log "Compressing ${ROOTFS_RAW} -> ${ROOTFS_XZ} (xz -T0 -6)..."
xz -T0 -6 -c "${ROOTFS_RAW}" > "${ROOTFS_XZ}"

for panel in ${PANELS}; do
  cp -f "${OUT_DIR}/boot-${panel}.img" "${RELEASE_DIR}/boot-${panel}.img"
done
cp -f "${OUT_DIR}/vbmeta.img" "${RELEASE_DIR}/vbmeta.img"

log "Building TWRP/OrangeFox flashable zips..."
"${SCRIPT_DIR}/build-flashable-zip.sh" \
  --rootfs-xz "${ROOTFS_XZ}" \
  --out-dir "${RELEASE_DIR}"

log "Generating SHA256SUMS..."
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

log "Release bundle ready in ${RELEASE_DIR}:"
ls -lh "${RELEASE_DIR}"
