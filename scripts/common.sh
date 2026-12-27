#!/usr/bin/env bash
# Shared build configuration and helpers for Xiaomi Redmi Note 7 (xiaomi-lavender) Home Server OS.

set -euo pipefail

export ROOT_DIR BUILD_DIR WORK_DIR OUT_DIR
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="${ROOT_DIR}/build"
WORK_DIR="${ROOT_DIR}/work"
OUT_DIR="${ROOT_DIR}/out"

# Load optional user overrides if present
if [[ -f "${ROOT_DIR}/config/build.env" ]]; then
  # shellcheck disable=SC1091
  source "${ROOT_DIR}/config/build.env"
fi

# Pinned reproducible defaults (overridable via env or config/build.env)
export KERNEL_REPO="${KERNEL_REPO:-https://github.com/sdm660-mainline/linux.git}"
export KERNEL_BRANCH="${KERNEL_BRANCH:-sdm660-7.3.y}"
export KERNEL_COMMIT="${KERNEL_COMMIT:-7a8151b7c7}"
export QCA_TOOLS_REPO="${QCA_TOOLS_REPO:-https://github.com/sdm660-mainline/qca-swiss-army-knife.git}"

export DEBIAN_SUITE="${DEBIAN_SUITE:-trixie}"
export DEBIAN_MIRROR="${DEBIAN_MIRROR:-http://deb.debian.org/debian}"
export DEBIAN_SECURITY_MIRROR="${DEBIAN_SECURITY_MIRROR:-http://deb.debian.org/debian-security}"

export ROOTFS_LABEL="${ROOTFS_LABEL:-LAVENDER_SRV}"
export ROOTFS_SIZE_MB="${ROOTFS_SIZE_MB:-5120}"

export DEFAULT_HOSTNAME="${DEFAULT_HOSTNAME:-lavender}"
export DEFAULT_TIMEZONE="${DEFAULT_TIMEZONE:-Asia/Damascus}"
export DEFAULT_USER="${DEFAULT_USER:-admin}"
export DEFAULT_PASSWORD="${DEFAULT_PASSWORD:-lavender}"

export CASAOS_VERSION="${CASAOS_VERSION:-v0.4.15}"
export DOCKGE_VERSION="${DOCKGE_VERSION:-1.5.0}"
export PANELS="${PANELS:-tianma shenchao boe}"

# Exact Qualcomm ABL v0 boot.img geometry for Xiaomi Redmi Note 7 (xiaomi-lavender)
export BOOT_BASE="0x00000000"
export BOOT_KERNEL_OFFSET="0x00008000"
export BOOT_RAMDISK_OFFSET="0x01000000"
export BOOT_SECOND_OFFSET="0x00f00000"
export BOOT_TAGS_OFFSET="0x00000100"
export BOOT_PAGESIZE="4096"
export BOOT_MAX_BYTES=$((64 * 1024 * 1024))
export VBMETA_BYTES=65536

log()  { printf '[lavender] %s\n' "$*"; }
warn() { printf '[lavender][WARN] %s\n' "$*" >&2; }
die()  { printf '[lavender][ERROR] %s\n' "$*" >&2; exit 1; }

require_cmd() {
  local cmd="$1"
  command -v "${cmd}" >/dev/null 2>&1 || die "Required command not found: ${cmd}"
}
