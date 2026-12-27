#!/usr/bin/env bash
set -euo pipefail

# Cross-compiles sdm660-mainline/linux (pinned sdm660-7.3.y @ 7a8151b7c7) for
# Xiaomi Redmi Note 7 (xiaomi-lavender) with full Docker/OCI, VPN, ZRAM, eMMC,
# pstore, USB gadget, and PM660 charger/UPS support + all 3 display panel DTBs.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

KERNEL_SRC="${BUILD_DIR}/linux-sdm660"
KERNEL_OBJ="${BUILD_DIR}/kernel-obj"
KERNEL_OUT="${BUILD_DIR}/kernel-out"
FRAGMENT="${ROOT_DIR}/config/kernel/lavender-server.fragment"
JOBS="${JOBS:-$(nproc)}"

require_cmd git
require_cmd make
require_cmd aarch64-linux-gnu-gcc

mkdir -p "${BUILD_DIR}" "${KERNEL_OBJ}" "${KERNEL_OUT}"

if [[ ! -d "${KERNEL_SRC}/.git" ]]; then
  log "Cloning ${KERNEL_REPO} (branch ${KERNEL_BRANCH})..."
  git clone --branch "${KERNEL_BRANCH}" --single-branch --depth 50 "${KERNEL_REPO}" "${KERNEL_SRC}"
fi

git -C "${KERNEL_SRC}" fetch origin "${KERNEL_BRANCH}" --depth 50 || true

if [[ -n "${KERNEL_COMMIT}" ]]; then
  if ! git -C "${KERNEL_SRC}" cat-file -e "${KERNEL_COMMIT}^{commit}" 2>/dev/null; then
    log "Fetching deeper history to locate pinned commit ${KERNEL_COMMIT}..."
    git -C "${KERNEL_SRC}" fetch origin "${KERNEL_COMMIT}" --depth 1 || \
      git -C "${KERNEL_SRC}" fetch --unshallow origin "${KERNEL_BRANCH}"
  fi
  log "Checking out pinned kernel commit ${KERNEL_COMMIT}..."
  git -C "${KERNEL_SRC}" checkout --detach "${KERNEL_COMMIT}"
else
  git -C "${KERNEL_SRC}" checkout "origin/${KERNEL_BRANCH}"
fi

ACTUAL_COMMIT="$(git -C "${KERNEL_SRC}" rev-parse --short=10 HEAD)"
log "Kernel HEAD: ${ACTUAL_COMMIT} ($(git -C "${KERNEL_SRC}" log -1 --format=%s))"

CFG_STAMP="${KERNEL_OBJ}/.lavender-cfg-hash"
WANT_HASH="$(printf '%s\n' "${ACTUAL_COMMIT}" | cat - "${FRAGMENT}" | sha256sum | awk '{print $1}')"
if [[ -f "${KERNEL_OBJ}/.config" && -f "${CFG_STAMP}" && "$(cat "${CFG_STAMP}")" == "${WANT_HASH}" ]]; then
  log "Reusing existing matching kernel .config for incremental build..."
else
  log "Generating sdm660_defconfig + lavender-server.fragment..."
  make -C "${KERNEL_SRC}" O="${KERNEL_OBJ}" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- sdm660_defconfig

  # Merge our server/Docker/UPS config fragment on top of sdm660_defconfig
  ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- \
    "${KERNEL_SRC}/scripts/kconfig/merge_config.sh" -m -O "${KERNEL_OBJ}" \
    "${KERNEL_OBJ}/.config" "${FRAGMENT}"

  make -C "${KERNEL_SRC}" O="${KERNEL_OBJ}" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- olddefconfig
  printf '%s\n' "${WANT_HASH}" > "${CFG_STAMP}"
fi

# Enforce critical bootloader cmdline safety & container options before compiling
for req in \
  CONFIG_CMDLINE_DROP_DANGEROUS_ANDROID_OPTIONS=y \
  CONFIG_NAMESPACES=y \
  CONFIG_CGROUPS=y \
  CONFIG_MEMCG=y \
  CONFIG_CGROUP_PIDS=y \
  CONFIG_OVERLAY_FS=y \
  CONFIG_VETH=y \
  CONFIG_BRIDGE=y \
  CONFIG_BRIDGE_NETFILTER=y \
  CONFIG_NF_NAT=y \
  CONFIG_IP_NF_IPTABLES=y \
  CONFIG_NFT_COMPAT=y \
  CONFIG_NETFILTER_XT_MATCH_ADDRTYPE=y \
  CONFIG_NETFILTER_XT_MATCH_CONNTRACK=y \
  CONFIG_SECCOMP=y \
  CONFIG_BPF_SYSCALL=y \
  CONFIG_POSIX_MQUEUE=y \
  CONFIG_KEYS=y \
  CONFIG_USER_NS=y \
  CONFIG_TUN=y \
  CONFIG_EXT4_FS=y \
  CONFIG_MMC_SDHCI_MSM=y \
  CONFIG_ZRAM=y \
  CONFIG_PSTORE_RAM=y \
  CONFIG_USB_CONFIGFS_RNDIS=y \
  CONFIG_USB_CONFIGFS_ECM=y; do
  if ! grep -qx "${req}" "${KERNEL_OBJ}/.config"; then
    die "Critical kernel config missing after olddefconfig: ${req}"
  fi
done
log "Verified all critical Docker/OCI, cmdline-drop, eMMC, ZRAM, pstore, and USB gadget configs."

log "Building arm64 Image, modules, and all 3 xiaomi-lavender DTBs (${JOBS} jobs)..."
make -C "${KERNEL_SRC}" O="${KERNEL_OBJ}" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- -j"${JOBS}" \
  Image modules \
  qcom/sdm660-xiaomi-lavender-tianma.dtb \
  qcom/sdm660-xiaomi-lavender-shenchao.dtb \
  qcom/sdm660-xiaomi-lavender-boe.dtb

KVER="$(make -s -C "${KERNEL_SRC}" O="${KERNEL_OBJ}" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- kernelrelease)"
log "Compiled kernel release: ${KVER}"

rm -rf "${KERNEL_OUT}/modules"
mkdir -p "${KERNEL_OUT}/modules"
make -C "${KERNEL_SRC}" O="${KERNEL_OBJ}" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- \
  INSTALL_MOD_PATH="${KERNEL_OUT}/modules" INSTALL_MOD_STRIP=1 modules_install

cp -f "${KERNEL_OBJ}/arch/arm64/boot/Image" "${KERNEL_OUT}/Image"
cp -f "${KERNEL_OBJ}/.config" "${KERNEL_OUT}/config-${KVER}"
printf '%s\n' "${KVER}" > "${KERNEL_OUT}/kernelrelease"
printf '%s\n' "${ACTUAL_COMMIT}" > "${KERNEL_OUT}/kernelcommit"

for panel in ${PANELS}; do
  dtb_src="${KERNEL_OBJ}/arch/arm64/boot/dts/qcom/sdm660-xiaomi-lavender-${panel}.dtb"
  [[ -f "${dtb_src}" ]] || die "Expected DTB not built: ${dtb_src}"
  cp -f "${dtb_src}" "${KERNEL_OUT}/sdm660-xiaomi-lavender-${panel}.dtb"
  log "Staged DTB: sdm660-xiaomi-lavender-${panel}.dtb ($(stat -c %s "${dtb_src}") bytes)"
done

log "Kernel build complete -> ${KERNEL_OUT}"
