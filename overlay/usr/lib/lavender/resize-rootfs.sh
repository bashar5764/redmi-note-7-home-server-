#!/usr/bin/env bash
set -euo pipefail

# Expands the root partition (for BalenaEtcher/Rufus MicroSD full-disk images like /dev/mmcblk1p1)
# AND expands the ext4 root filesystem on first boot to fill 100% of internal eMMC userdata
# (32/64/128 GB) OR 100% of the MicroSD card (16/32/64/128/256+ GB).

STAMP="/var/lib/lavender/rootfs-resized"
[[ -f "${STAMP}" ]] && exit 0

ROOT_DEV="$(findmnt -n -o SOURCE / || true)"
if [[ -z "${ROOT_DEV}" || ! -b "${ROOT_DEV}" ]]; then
  echo "[lavender-resize] Could not resolve block device for / (${ROOT_DEV})"
  exit 0
fi

# Detect parent whole-disk & partition number when running from a partitioned SD/virtio disk
# (e.g. /dev/mmcblk1p1 -> disk=/dev/mmcblk1 part=1; /dev/vda1 -> disk=/dev/vda part=1).
# Never touch internal eMMC GPT (/dev/mmcblk0p66) where userdata is fixed!
PKNAME="$(lsblk -no PKNAME "${ROOT_DEV}" 2>/dev/null | head -n 1 || true)"
PARTNUM="$(lsblk -no PARTN "${ROOT_DEV}" 2>/dev/null | head -n 1 || true)"

if [[ -n "${PKNAME}" && -n "${PARTNUM}" && "${PKNAME}" != "mmcblk0" ]]; then
  PARENT_DISK="/dev/${PKNAME}"
  if [[ -b "${PARENT_DISK}" ]] && command -v parted >/dev/null 2>&1; then
    echo "[lavender-resize] Growing partition ${PARTNUM} on ${PARENT_DISK} to 100% of disk..."
    # NOTE: Do NOT pass -s (--script), because parted refuses to resize a mounted partition in script mode!
    printf 'Yes\n100%%\n' | parted ---pretend-input-tty "${PARENT_DISK}" resizepart "${PARTNUM}" 100% || true
    partx -u "${PARENT_DISK}" 2>/dev/null || partprobe "${PARENT_DISK}" 2>/dev/null || true
    udevadm settle 2>/dev/null || sleep 1
  fi
fi

echo "[lavender-resize] Expanding ext4 filesystem on ${ROOT_DEV}..."
resize2fs "${ROOT_DEV}" || true
mkdir -p /var/lib/lavender
touch "${STAMP}"
echo "[lavender-resize] Root filesystem resize complete."
