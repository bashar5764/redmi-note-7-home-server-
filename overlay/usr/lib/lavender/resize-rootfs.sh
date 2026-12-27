#!/usr/bin/env bash
set -euo pipefail

# Expands the ext4 root filesystem on first boot to fill the full internal eMMC
# userdata partition across 32 GB, 64 GB, and 128 GB Redmi Note 7 variants.

STAMP="/var/lib/lavender/rootfs-resized"
[[ -f "${STAMP}" ]] && exit 0

ROOT_DEV="$(findmnt -n -o SOURCE / || true)"
if [[ -z "${ROOT_DEV}" || ! -b "${ROOT_DEV}" ]]; then
  echo "[lavender-resize] Could not resolve block device for / (${ROOT_DEV})"
  exit 0
fi

echo "[lavender-resize] Expanding ext4 filesystem on ${ROOT_DEV}..."
resize2fs "${ROOT_DEV}" || true
mkdir -p /var/lib/lavender
touch "${STAMP}"
echo "[lavender-resize] Root filesystem resize complete."
