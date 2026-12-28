#!/usr/bin/env bash
set -euo pipefail

# Deep stability audit of the built Debian 13 (Trixie) arm64 rootfs and final image
# for Xiaomi Redmi Note 7 (xiaomi-lavender). Supports EDITION=emmc and EDITION=dualboot-sd.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../scripts/common.sh
source "${SCRIPT_DIR}/../scripts/common.sh"

ROOTFS_DIR="${WORK_DIR}/rootfs"
OUT_IMG="${OUT_ROOTFS_IMG}"

[[ -d "${ROOTFS_DIR}/etc" ]] || die "Rootfs directory not found: ${ROOTFS_DIR} (run make rootfs first)"
[[ -f "${OUT_IMG}" ]] || die "Built rootfs image not found: ${OUT_IMG}"

echo "=== Deep Stability Audit for Xiaomi Redmi Note 7 Debian Home Server (EDITION=${EDITION}) ==="

# 1. Verify offline boot-stall wait-online services are masked
for masked in systemd-networkd-wait-online.service NetworkManager-wait-online.service; do
  target="$(readlink "${ROOTFS_DIR}/etc/systemd/system/${masked}" 2>/dev/null || true)"
  [[ "${target}" == "/dev/null" ]] || die "Expected ${masked} masked -> /dev/null, got '${target:-unmasked}'"
done
echo "[PASS] Offline boot-stall services masked."

# 2. Verify all required systemd services & timers are enabled
REQUIRED_WANTS=(
  "multi-user.target.wants/NetworkManager.service"
  "multi-user.target.wants/ssh.service"
  "multi-user.target.wants/avahi-daemon.service"
  "multi-user.target.wants/docker.service"
  "multi-user.target.wants/caddy.service"
  "multi-user.target.wants/smbd.service"
  "multi-user.target.wants/ufw.service"
  "multi-user.target.wants/fail2ban.service"
  "multi-user.target.wants/tailscaled.service"
  "multi-user.target.wants/dockge.service"
  "multi-user.target.wants/casaos-gateway.service"
  "multi-user.target.wants/lavender-resize-rootfs.service"
  "multi-user.target.wants/lavender-firstboot-firmware.service"
  "multi-user.target.wants/lavender-autotune.service"
  "multi-user.target.wants/lavender-firewall-init.service"
  "multi-user.target.wants/lavender-usb-gadget.service"
  "multi-user.target.wants/lavender-ups-guard.service"
  "multi-user.target.wants/lavender-status-tui.service"
  "timers.target.wants/lavender-net-watchdog.timer"
  "timers.target.wants/lavender-backup.timer"
)
for rel in "${REQUIRED_WANTS[@]}"; do
  [[ -L "${ROOTFS_DIR}/etc/systemd/system/${rel}" ]] || die "Required unit not enabled: ${rel}"
done
echo "[PASS] All ${#REQUIRED_WANTS[@]} required systemd units & timers enabled."

# 3. Verify core binaries installed in target rootfs
for bin in \
  usr/bin/docker \
  usr/libexec/docker/cli-plugins/docker-compose \
  usr/bin/caddy \
  usr/sbin/smbd \
  usr/sbin/tailscaled \
  usr/bin/casaos \
  usr/bin/casaos-gateway \
  usr/bin/lavender-doctor \
  usr/bin/lavender-setup \
  usr/bin/lavender-backup \
  usr/bin/lavender-stacks \
  usr/bin/lavender-dualboot \
  usr/bin/lavender-status-tui \
  usr/lib/lavender/firewall-init.sh \
  usr/local/bin/pil-squasher \
  usr/local/lib/lavender/ath10k-fwencoder; do
  [[ -x "${ROOTFS_DIR}/${bin}" ]] || die "Missing executable in rootfs: /${bin}"
done
[[ -d "${ROOTFS_DIR}/opt/dockge/frontend-dist" ]] || die "Dockge frontend-dist/ missing in /opt/dockge/frontend-dist"
[[ -d "${ROOTFS_DIR}/opt/dockge/node_modules" ]] || die "Dockge node_modules missing in /opt/dockge"
echo "[PASS] Docker CE, Compose v2, CasaOS, Dockge, Caddy, Samba, Tailscale, and Lavender CLIs verified."

# 4. Verify CA trust store non-empty
CA_CERT="${ROOTFS_DIR}/etc/ssl/certs/ca-certificates.crt"
[[ -s "${CA_CERT}" ]] || die "CA certificate bundle missing or empty: ${CA_CERT}"
grep -q "BEGIN CERTIFICATE" "${CA_CERT}" || die "CA bundle contains no valid PEM certificates"
echo "[PASS] CA trust store verified ($(stat -c %s "${CA_CERT}") bytes)."

# 5. Verify PR #188 WCN3990 firmware-5.bin patch applied
[[ -s "${ROOTFS_DIR}/var/lib/lavender/ath10k-fw-patched.sha256" ]] || die "PR #188 ath10k firmware patch stamp missing!"
[[ -f "${ROOTFS_DIR}/etc/apt/apt.conf.d/99-lavender-ath10k-fw" ]] || die "APT Post-Invoke hook for ath10k missing!"
echo "[PASS] WCN3990 PR #188 firmware-5.bin feature patch & APT hook verified."

# 6. Verify edition-specific fstab, SSH-safe firewall init, and zero build leftovers
grep -q '22/tcp' "${ROOTFS_DIR}/usr/lib/lavender/firewall-init.sh" || die "firewall-init.sh missing 22/tcp allow rule!"
[[ ! -e "${ROOTFS_DIR}/usr/bin/qemu-aarch64-static" ]] || die "Build-only qemu-aarch64-static left inside rootfs!"
[[ ! -e "${ROOTFS_DIR}/usr/sbin/policy-rc.d" ]] || die "Build-only policy-rc.d left inside rootfs!"
grep -q "EDITION=${EDITION}" "${ROOTFS_DIR}/etc/lavender/edition" || die "/etc/lavender/edition does not match EDITION=${EDITION}"
grep -q "LABEL=${ROOTFS_LABEL}" "${ROOTFS_DIR}/etc/fstab" || die "/etc/fstab missing LABEL=${ROOTFS_LABEL}"
if [[ "${EDITION}" == "dualboot-sd" ]]; then
  if grep -q '/mnt/sd' "${ROOTFS_DIR}/etc/fstab"; then
    die "Dual-Boot MicroSD /etc/fstab must NOT contain /mnt/sd mount entry (would conflict with root mmcblk1p1)!"
  fi
fi
echo "[PASS] Edition (${EDITION}), SSH-safe firewall init, fstab, and zero build leftovers verified."

# 7. Verify ext4 filesystem integrity on final packed image
e2fsck -fn "${OUT_IMG}" >/dev/null
echo "[PASS] e2fsck -fn clean on ${OUT_IMG}."

echo "=== Deep Stability Audit PASSED (${EDITION}) ==="
