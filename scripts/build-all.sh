#!/usr/bin/env bash
set -euo pipefail

# Runs the complete reproducible end-to-end build pipeline inside the Docker builder:
#   1. Cross-compile sdm660-7.3.y kernel + Tianma/Shenchao/BOE DTBs
#   2. Build Debian 13 (Trixie) arm64 server rootfs + initramfs
#   3. Pack boot-{tianma,shenchao,boe}.img + vbmeta.img
#   4. Compress rootfs, build TWRP/OrangeFox flashable zips, and write SHA256SUMS

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

log "=== [1/4] Cross-compiling sdm660-mainline kernel & DTBs ==="
"${SCRIPT_DIR}/build-kernel.sh"

log "=== [2/4] Building Debian ${DEBIAN_SUITE} arm64 server rootfs ==="
"${SCRIPT_DIR}/build-rootfs.sh"

log "=== [3/4] Packing panel boot images & AVB-disabled vbmeta.img ==="
"${SCRIPT_DIR}/build-bootimg.sh"

log "=== [4/4] Building release bundle, TWRP zips & SHA256SUMS ==="
"${SCRIPT_DIR}/build-release-bundle.sh"

log "=== Complete end-to-end build finished -> ${OUT_DIR}/release ==="
