#!/usr/bin/env bash
set -euo pipefail

# Wraps a raw ext4 rootfs image (LABEL=LAVENDER_SD) into a 4 MiB-aligned single-partition
# MBR (DOS) full-disk MicroSD card image ready for 2-click flashing via BalenaEtcher, Rufus,
# Raspberry Pi Imager, or `dd`.
# On first boot, lavender-resize-rootfs.service automatically expands partition 1 + ext4 to
# fill 100% of any 16 GB, 32 GB, 64 GB, 128 GB, 256 GB, or 512 GB MicroSD card!

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export EDITION="dualboot-sd"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

require_cmd parted
require_cmd dd
require_cmd stat

ROOTFS_RAW="${1:-${OUT_ROOTFS_IMG}}"
SD_IMG="${2:-${OUT_SDCARD_IMG}}"

[[ -f "${ROOTFS_RAW}" ]] || die "Dual-boot rootfs image not found: ${ROOTFS_RAW}"

PART_OFFSET_BYTES=$((4 * 1024 * 1024))   # 4 MiB alignment (sector 8192) for optimal SD flash performance
PART_OFFSET_SECTORS=8192
ROOTFS_BYTES="$(stat -c %s "${ROOTFS_RAW}")"
# Round rootfs size up to a 1 MiB boundary and add 4 MiB header + 2 MiB trailing slack
ALIGN_MB=$(( (ROOTFS_BYTES + 1048575) / 1048576 ))
TOTAL_BYTES=$(( PART_OFFSET_BYTES + (ALIGN_MB * 1024 * 1024) + (2 * 1024 * 1024) ))
PART_SECTORS=$(( (ALIGN_MB * 1024 * 1024) / 512 ))
PART_END_SECTOR=$(( PART_OFFSET_SECTORS + PART_SECTORS - 1 ))

log "Creating MBR full-disk MicroSD image (${TOTAL_BYTES} bytes) -> ${SD_IMG}..."
rm -f "${SD_IMG}"
truncate -s "${TOTAL_BYTES}" "${SD_IMG}"

# Write clean DOS/MBR partition table: Partition 1 = Linux (0x83), starting at sector 8192
parted -s "${SD_IMG}" mklabel msdos
parted -s -a none "${SD_IMG}" unit s mkpart primary ext4 "${PART_OFFSET_SECTORS}" "${PART_END_SECTOR}"

# Copy the ext4 rootfs directly into partition 1 offset (sparse-preserving)
dd if="${ROOTFS_RAW}" of="${SD_IMG}" bs=1M seek=4 conv=notrunc,sparse status=none

log "Verified partition table of ${SD_IMG}:"
parted -s "${SD_IMG}" unit s print
log "BalenaEtcher/Rufus MicroSD disk image ready: ${SD_IMG} ($(du -h "${SD_IMG}" | cut -f1) on disk)"
