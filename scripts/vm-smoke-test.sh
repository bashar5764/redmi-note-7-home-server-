#!/usr/bin/env bash
set -euo pipefail

# Automated Live QEMU aarch64 VM Smoke Test (`make vm-smoke`)
# Boots an isolated copy of out/debian-lavender-server.img using Debian Trixie's generic
# linux-image-arm64 virt kernel (strictly temporary for QEMU; original image untouched),
# SSHes into the live system, and asserts:
#   - Zero unexpected failed systemd units
#   - Docker Engine + Compose v2 active
#   - Caddy (:80), CasaOS (:8080), and Dockge (:5001) return HTTP 200
#   - lavender-doctor --check passes
#   - lavender-ups-guard.service active and writing /run/lavender/ups-state.json
#   - lavender-status-tui --once renders dashboard + ASCII QR
#   - lavender-setup --help and lavender-stacks list succeed

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

require_cmd qemu-system-aarch64
require_cmd sshpass
require_cmd ssh
require_cmd docker

ROOTFS_IMG="${OUT_DIR}/debian-lavender-server.img"
WORK_VM="${LAVENDER_VM_WORKDIR:-/tmp/lavender-vm-smoke}"
SSH_PORT="${LAVENDER_VM_SSH_PORT:-2222}"
QEMU_PID=""

[[ -f "${ROOTFS_IMG}" ]] || die "Built rootfs image not found: ${ROOTFS_IMG} (run make rootfs first)"

cleanup() {
  if [[ -n "${QEMU_PID}" ]] && kill -0 "${QEMU_PID}" 2>/dev/null; then
    kill "${QEMU_PID}" 2>/dev/null || true
    wait "${QEMU_PID}" 2>/dev/null || true
  fi
}
trap cleanup EXIT

mkdir -p "${WORK_VM}"
VIRT_DIR="${WORK_VM}/virt-kernel"

# 1. Fetch Debian Trixie generic arm64 virt kernel + initrd + modules once (cached in WORK_VM)
if [[ ! -f "${VIRT_DIR}/vmlinuz" || ! -f "${VIRT_DIR}/initrd.img" ]]; then
  log "Preparing Debian ${DEBIAN_SUITE} generic arm64 virt kernel for QEMU..."
  rm -rf "${VIRT_DIR}"
  mkdir -p "${VIRT_DIR}"
  docker run --rm --privileged \
    -v "${VIRT_DIR}:/virt" \
    lavender-debian-builder:latest bash -euo pipefail -c "
      mmdebstrap --arch=arm64 --variant=minbase --dpkgopt='force-unsafe-io' --include=linux-image-arm64,initramfs-tools \
        ${DEBIAN_SUITE} /tmp/virt-sys ${DEBIAN_MIRROR}
      cp -f /tmp/virt-sys/boot/vmlinuz-* /virt/vmlinuz
      cp -f /tmp/virt-sys/boot/initrd.img-* /virt/initrd.img
      mkdir -p /virt/modules
      cp -a /tmp/virt-sys/usr/lib/modules/* /virt/modules/
      rm -rf /tmp/virt-sys
    "
fi

# 2. Clone built rootfs into an isolated VM disk & inject ONLY temporary virt kernel modules
VM_DISK="${WORK_VM}/vm-rootfs.img"
log "Cloning isolated VM copy of ${ROOTFS_IMG} -> ${VM_DISK}..."
cp --sparse=always "${ROOTFS_IMG}" "${VM_DISK}"

docker run --rm --privileged \
  -v "${WORK_VM}:/vm" \
  lavender-debian-builder:latest bash -euo pipefail -c '
    mkdir -p /mnt/vm
    mount -o loop /vm/vm-rootfs.img /mnt/vm
    cp -a /vm/virt-kernel/modules/* /mnt/vm/usr/lib/modules/
    umount /mnt/vm
  '

# 3. Boot QEMU aarch64 VM
log "Booting Debian ${DEBIAN_SUITE} arm64 Home Server in qemu-system-aarch64 (SSH port ${SSH_PORT})..."
qemu-system-aarch64 \
  -machine virt \
  -cpu cortex-a53 \
  -smp 4 \
  -m 2048 \
  -nographic \
  -kernel "${VIRT_DIR}/vmlinuz" \
  -initrd "${VIRT_DIR}/initrd.img" \
  -append "root=LABEL=${ROOTFS_LABEL} rw rootwait console=ttyAMA0 systemd.unit=multi-user.target" \
  -drive "if=virtio,format=raw,file=${VM_DISK}" \
  -netdev "user,id=net0,hostfwd=tcp:127.0.0.1:${SSH_PORT}-:22" \
  -device virtio-net-pci,netdev=net0,romfile="" \
  > "${WORK_VM}/qemu-serial.log" 2>&1 &
QEMU_PID=$!

# Wait up to 180s for SSH inside TCG QEMU
SSH_OPTS=(-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=5 -p "${SSH_PORT}")
READY=0
for i in $(seq 1 60); do
  if ! kill -0 "${QEMU_PID}" 2>/dev/null; then
    tail -n 50 "${WORK_VM}/qemu-serial.log" || true
    die "QEMU exited prematurely during boot!"
  fi
  if sshpass -p "${DEFAULT_PASSWORD}" ssh "${SSH_OPTS[@]}" "root@127.0.0.1" "true" >/dev/null 2>&1; then
    READY=1
    log "VM SSH reachable after $((i * 3))s."
    break
  fi
  sleep 3
done

if [[ "${READY}" != "1" ]]; then
  tail -n 60 "${WORK_VM}/qemu-serial.log" || true
  die "Timed out waiting for QEMU VM SSH on port ${SSH_PORT}."
fi

# Give systemd + CasaOS + Dockge + Docker a moment to settle under TCG emulation
sleep 15

log "Running live in-VM smoke assertions..."
sshpass -p "${DEFAULT_PASSWORD}" ssh "${SSH_OPTS[@]}" "root@127.0.0.1" bash -euo pipefail <<'EOF'
  echo "=== [VM] Systemd status ==="
  systemctl --failed --no-pager || true
  FAILED_UNITS="$(systemctl --failed --no-legend --plain | awk '{print $1}' | grep -vE '^(systemd-remount-fs|fstrim)' || true)"
  if [[ -n "${FAILED_UNITS}" ]]; then
    echo "Unexpected failed systemd units:"
    echo "${FAILED_UNITS}"
    exit 1
  fi
  echo "[PASS] Zero unexpected failed systemd units."

  echo "=== [VM] Docker Engine & Compose v2 ==="
  docker info >/dev/null
  docker compose version
  echo "[PASS] Docker Engine & Compose v2 active."

  echo "=== [VM] Web UI HTTP 200 Checks (CasaOS :8080, Caddy :80, Dockge :5001) ==="
  check_http() {
    local name="$1" url="$2"
    local code=""
    for _ in $(seq 1 40); do
      code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 "${url}" || true)"
      if [[ "${code}" == "200" || "${code}" == "301" || "${code}" == "302" ]]; then
        echo "[PASS] ${name} (${url}) -> HTTP ${code}"
        return 0
      fi
      sleep 2
    done
    echo "[FAIL] ${name} (${url}) returned HTTP ${code:-err}" >&2
    return 1
  }
  check_http "CasaOS Gateway" "http://127.0.0.1:8080/"
  check_http "Caddy Proxy"    "http://127.0.0.1:80/"
  check_http "Dockge UI"      "http://127.0.0.1:5001/"

  echo "=== [VM] Lavender Daemons, Firewall & CLIs ==="
  ufw status | grep -q "Status: active"
  ufw status | grep -q "22/tcp"
  systemctl is-active --quiet lavender-ups-guard.service
  test -s /run/lavender/ups-state.json
  lavender-doctor --check
  TUI_OUT="$(lavender-status-tui --once)"
  grep -q "LAVENDER HOME SERVER" <<< "${TUI_OUT}"
  grep -q "Scan QR to open Web Dashboard" <<< "${TUI_OUT}"
  lavender-setup --help >/dev/null
  STACKS_OUT="$(lavender-stacks list)"
  grep -q "adguard-home" <<< "${STACKS_OUT}"
  echo "[PASS] All Lavender services, UFW firewall, Web UIs, and CLIs verified live in QEMU aarch64!"
EOF

log "=== QEMU aarch64 VM Smoke Test PASSED! ==="
