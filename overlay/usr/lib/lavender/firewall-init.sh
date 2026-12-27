#!/usr/bin/env bash
set -euo pipefail

# Applies Lavender Home Server UFW firewall rules on first live boot (against the real
# running kernel + nftables/iptables) and enables UFW ONLY after verifying SSH (22/tcp)
# is explicitly allowed. Prevents chroot UFW lockouts.

STAMP="/var/lib/lavender/firewall-initialized"
[[ -f "${STAMP}" ]] && exit 0

command -v ufw >/dev/null 2>&1 || exit 0

ufw --force reset >/dev/null
ufw default deny incoming >/dev/null
ufw default allow outgoing >/dev/null
ufw allow 22/tcp comment "SSH" >/dev/null
ufw allow 80/tcp comment "Caddy HTTP / CasaOS" >/dev/null
ufw allow 443/tcp comment "Caddy HTTPS" >/dev/null
ufw allow 5001/tcp comment "Dockge" >/dev/null
ufw allow 8080/tcp comment "CasaOS Direct" >/dev/null
ufw allow 445/tcp comment "Samba SMB" >/dev/null
ufw allow 5353/udp comment "Avahi mDNS" >/dev/null
ufw allow 41641/udp comment "Tailscale" >/dev/null
ufw allow 51820/udp comment "WireGuard" >/dev/null
ufw allow from 172.16.42.0/24 comment "USB-C Recovery Gadget" >/dev/null

# Safety check: never enable UFW unless 22/tcp is present in added rules
if ! ufw show added | grep -q '22/tcp'; then
  echo "[lavender-firewall] ERROR: 22/tcp missing from UFW rules; refusing to enable firewall!" >&2
  exit 1
fi

ufw --force enable >/dev/null
mkdir -p /var/lib/lavender
touch "${STAMP}"
echo "[lavender-firewall] UFW rules applied and enabled safely."
