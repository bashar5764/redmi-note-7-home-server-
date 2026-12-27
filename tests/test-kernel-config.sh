#!/usr/bin/env bash
set -euo pipefail

# Verifies config/kernel/lavender-server.fragment (and compiled build/kernel-obj/.config
# when present) for every critical Docker/Moby feature, bootloader cmdline safety,
# WCN3990 Wi-Fi, eMMC, ZRAM, pstore, USB gadget, and PM660 UPS charger support.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
FRAGMENT="${ROOT_DIR}/config/kernel/lavender-server.fragment"
BUILT_CFG="${ROOT_DIR}/build/kernel-obj/.config"

REQUIRED_EXACT=(
  "CONFIG_CMDLINE_DROP_DANGEROUS_ANDROID_OPTIONS=y"
  "CONFIG_NAMESPACES=y"
  "CONFIG_NET_NS=y"
  "CONFIG_PID_NS=y"
  "CONFIG_IPC_NS=y"
  "CONFIG_UTS_NS=y"
  "CONFIG_USER_NS=y"
  "CONFIG_CGROUPS=y"
  "CONFIG_CGROUP_CPUACCT=y"
  "CONFIG_CGROUP_DEVICE=y"
  "CONFIG_CGROUP_FREEZER=y"
  "CONFIG_CGROUP_SCHED=y"
  "CONFIG_CPUSETS=y"
  "CONFIG_MEMCG=y"
  "CONFIG_CGROUP_PIDS=y"
  "CONFIG_OVERLAY_FS=y"
  "CONFIG_VETH=y"
  "CONFIG_BRIDGE=y"
  "CONFIG_BRIDGE_NETFILTER=y"
  "CONFIG_NF_NAT=y"
  "CONFIG_IP_NF_IPTABLES=y"
  "CONFIG_NFT_COMPAT=y"
  "CONFIG_NETFILTER_XT_MATCH_ADDRTYPE=y"
  "CONFIG_NETFILTER_XT_MATCH_CONNTRACK=y"
  "CONFIG_SECCOMP=y"
  "CONFIG_BPF_SYSCALL=y"
  "CONFIG_POSIX_MQUEUE=y"
  "CONFIG_KEYS=y"
  "CONFIG_TUN=y"
  "CONFIG_IPV6=y"
  "CONFIG_MMC=y"
  "CONFIG_MMC_SDHCI_MSM=y"
  "CONFIG_EXT4_FS=y"
  "CONFIG_VFAT_FS=y"
  "CONFIG_ZRAM=y"
  "CONFIG_ZRAM_BACKEND_ZSTD=y"
  "CONFIG_PSTORE=y"
  "CONFIG_PSTORE_RAM=y"
  "CONFIG_PSTORE_CONSOLE=y"
  "CONFIG_USB_DWC3=y"
  "CONFIG_USB_CONFIGFS_RNDIS=y"
  "CONFIG_USB_CONFIGFS_ECM=y"
  "CONFIG_WATCHDOG=y"
  "CONFIG_BATTERY_PMI8998_FG=y"
)

REQUIRED_TRISTATE=(
  "CONFIG_IP_NF_FILTER"
  "CONFIG_IP_NF_NAT"
  "CONFIG_IP_NF_TARGET_MASQUERADE"
  "CONFIG_CHARGER_QCOM_SMB2"
  "CONFIG_WIREGUARD"
  "CONFIG_ATH10K_SNOC"
  "CONFIG_EXFAT_FS"
  "CONFIG_F2FS_FS"
  "CONFIG_EROFS_FS"
)

check_file() {
  local cfg="$1"
  local missing=0
  for opt in "${REQUIRED_EXACT[@]}"; do
    if ! grep -qx "${opt}" "${cfg}"; then
      echo "  [FAIL] Missing exact option in ${cfg}: ${opt}" >&2
      missing=$((missing + 1))
    fi
  done
  for sym in "${REQUIRED_TRISTATE[@]}"; do
    if ! grep -Eq "^${sym}=(y|m)$" "${cfg}"; then
      echo "  [FAIL] Missing tristate option (y/m) in ${cfg}: ${sym}" >&2
      missing=$((missing + 1))
    fi
  done
  (( missing == 0 ))
}

check_file "${FRAGMENT}"
echo "  [PASS] Kernel fragment satisfies all Docker/OCI + xiaomi-lavender requirements."

if [[ -f "${BUILT_CFG}" ]]; then
  check_file "${BUILT_CFG}"
  echo "  [PASS] Compiled kernel .config (${BUILT_CFG}) verified."
fi
