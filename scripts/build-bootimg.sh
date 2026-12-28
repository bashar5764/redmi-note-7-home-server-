#!/usr/bin/env bash
set -euo pipefail

# Packs Android v0 boot images for all 3 Redmi Note 7 display panels plus disabled-AVB vbmeta.img.
#   EDITION=emmc         -> out/boot-{tianma,shenchao,boe}.img     (root=LABEL=LAVENDER_SRV)
#   EDITION=dualboot-sd  -> out/boot-sd-{tianma,shenchao,boe}.img  (root=LABEL=LAVENDER_SD)

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

KERNEL_IMAGE="${BUILD_DIR}/kernel-out/Image"
DTB_DIR="${BUILD_DIR}/kernel-out"
INITRAMFS="${BUILD_DIR}/kernel-out/initramfs-lavender.img"
ALLOW_MINIMAL_INITRAMFS="no"

usage() {
  cat <<EOF
Usage: $0 [options]
  --edition <emmc|dualboot-sd> Target edition (default: ${EDITION})
  --kernel <path>              Path to arm64 Image (default: build/kernel-out/Image)
  --dtb-dir <dir>              Directory containing sdm660-xiaomi-lavender-{tianma,shenchao,boe}.dtb
  --initramfs <path>           Path to initramfs cpio image (default: build/kernel-out/initramfs-lavender.img)
  --minimal-initramfs          Generate a minimal gzip cpio stub if initramfs does not exist yet
  --panels "<list>"            Space-separated panel list (default: "${PANELS}")
  --out-dir <dir>              Output directory (default: out/)
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --edition)
      EDITION="$2"
      if [[ "${EDITION}" == "dualboot-sd" ]]; then
        ROOTFS_LABEL="LAVENDER_SD"
        BOOT_PREFIX="boot-sd"
      else
        ROOTFS_LABEL="LAVENDER_SRV"
        BOOT_PREFIX="boot"
      fi
      shift 2
      ;;
    --kernel) KERNEL_IMAGE="$2"; shift 2 ;;
    --dtb-dir) DTB_DIR="$2"; shift 2 ;;
    --initramfs) INITRAMFS="$2"; shift 2 ;;
    --minimal-initramfs) ALLOW_MINIMAL_INITRAMFS="yes"; shift ;;
    --panels) PANELS="$2"; shift 2 ;;
    --out-dir) OUT_DIR="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) die "Unknown argument: $1" ;;
  esac
done

require_cmd gzip
require_cmd python3
[[ -f "${KERNEL_IMAGE}" ]] || die "Kernel Image not found: ${KERNEL_IMAGE}"

mkdir -p "${OUT_DIR}"
TMP_WORK="$(mktemp -d)"
trap 'rm -rf "${TMP_WORK}"' EXIT

if [[ ! -f "${INITRAMFS}" ]]; then
  if [[ "${ALLOW_MINIMAL_INITRAMFS}" == "yes" ]]; then
    warn "Initramfs not found at ${INITRAMFS}; creating minimal gzip cpio stub."
    mkdir -p "${TMP_WORK}/initrd"
    printf 'lavender-minimal-initrd\n' > "${TMP_WORK}/initrd/README"
    (cd "${TMP_WORK}/initrd" && find . | cpio -o -H newc --quiet | gzip -9 > "${TMP_WORK}/initramfs-minimal.img")
    INITRAMFS="${TMP_WORK}/initramfs-minimal.img"
  else
    die "Initramfs not found at ${INITRAMFS}. Run scripts/build-rootfs.sh first or pass --minimal-initramfs."
  fi
fi

CMDLINE="root=LABEL=${ROOTFS_LABEL} rw rootwait console=tty0 loglevel=4 panic=10 pd_ignore_unused clk_ignore_unused"

log "Compressing arm64 kernel Image with gzip -9 (cmdline: root=LABEL=${ROOTFS_LABEL})..."
gzip -9 -c "${KERNEL_IMAGE}" > "${TMP_WORK}/Image.gz"

for panel in ${PANELS}; do
  dtb_path="${DTB_DIR}/sdm660-xiaomi-lavender-${panel}.dtb"
  [[ -f "${dtb_path}" ]] || die "DTB not found for panel '${panel}': ${dtb_path}"

  combined="${TMP_WORK}/Image.gz-dtb-${panel}"
  out_boot="${OUT_DIR}/${BOOT_PREFIX}-${panel}.img"

  cat "${TMP_WORK}/Image.gz" "${dtb_path}" > "${combined}"

  # Keep board name <= 15 bytes for AOSP v0 header
  board_name="lav-${panel}"
  if [[ "${EDITION}" == "dualboot-sd" ]]; then
    board_name="lsd-${panel}"
  fi

  python3 "${SCRIPT_DIR}/mkbootimg-v0.py" \
    --kernel "${combined}" \
    --ramdisk "${INITRAMFS}" \
    --base "${BOOT_BASE}" \
    --kernel_offset "${BOOT_KERNEL_OFFSET}" \
    --ramdisk_offset "${BOOT_RAMDISK_OFFSET}" \
    --second_offset "${BOOT_SECOND_OFFSET}" \
    --tags_offset "${BOOT_TAGS_OFFSET}" \
    --pagesize "${BOOT_PAGESIZE}" \
    --cmdline "${CMDLINE}" \
    --board "${board_name}" \
    -o "${out_boot}"

  size_bytes="$(stat -c %s "${out_boot}")"
  if (( size_bytes > BOOT_MAX_BYTES )); then
    die "${BOOT_PREFIX}-${panel}.img exceeds 64 MiB partition limit (${size_bytes} > ${BOOT_MAX_BYTES})!"
  fi
  log "Packed ${out_boot} (${size_bytes} bytes / $((size_bytes / 1024 / 1024)) MiB, board=${board_name})"
done

log "Generating AVB-disabled vbmeta.img (${VBMETA_BYTES} bytes)..."
python3 "${SCRIPT_DIR}/make-vbmeta.py" --size "${VBMETA_BYTES}" -o "${OUT_DIR}/vbmeta.img"
log "Boot image & vbmeta packaging complete (${EDITION})."
