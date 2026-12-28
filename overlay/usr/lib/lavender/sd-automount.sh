#!/usr/bin/env bash
set -euo pipefail

# Safely auto-mounts optional microSD card (/dev/mmcblk1p1) at /mnt/sd for NAS, media, and backups.
# In Dual-Boot MicroSD edition, /dev/mmcblk1p1 IS already the root filesystem (/), so skip cleanly.

DEV="${1:-/dev/mmcblk1p1}"
MOUNT_POINT="/mnt/sd"

[[ -b "${DEV}" ]] || exit 0

ROOT_DEV="$(findmnt -n -o SOURCE / 2>/dev/null || true)"
if [[ "${ROOT_DEV}" == "${DEV}" ]]; then
  exit 0
fi

mkdir -p "${MOUNT_POINT}"

if mountpoint -q "${MOUNT_POINT}"; then
  exit 0
fi

FSTYPE="$(blkid -o value -s TYPE "${DEV}" 2>/dev/null || true)"
case "${FSTYPE}" in
  ext4|ext3|f2fs|btrfs)
    mount -o defaults,noatime "${DEV}" "${MOUNT_POINT}"
    ;;
  vfat|exfat)
    mount -o defaults,noatime,uid=1000,gid=1000,umask=0022 "${DEV}" "${MOUNT_POINT}"
    ;;
  *)
    mount -o defaults,noatime "${DEV}" "${MOUNT_POINT}" || exit 0
    ;;
esac

mkdir -p "${MOUNT_POINT}/backups" "${MOUNT_POINT}/media" "${MOUNT_POINT}/share" 2>/dev/null || true
logger -t lavender-sd "Mounted microSD ${DEV} (${FSTYPE:-auto}) at ${MOUNT_POINT}"
