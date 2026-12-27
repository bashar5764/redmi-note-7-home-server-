#!/usr/bin/env bash
set -euo pipefail

# Always-on emergency USB-C Peripheral Gadget SSH (172.16.42.1/24) + isolated dnsmasq DHCP.
# Starts early (Before=docker.service) so plugging a USB-C cable into any PC always gives
# instant out-of-band SSH recovery even if Wi-Fi fails.

GADGET_DIR="/sys/kernel/config/usb_gadget/lavender"
USB_IFACE="usb0"
USB_IP="172.16.42.1"
DNSMASQ_PID="/run/lavender-usb-dnsmasq.pid"

if [[ ! -d /sys/class/udc ]] || [[ -z "$(ls -A /sys/class/udc 2>/dev/null || true)" ]]; then
  echo "[lavender-usb] No UDC controller found (VM or non-gadget host); skipping USB gadget setup."
  exit 0
fi

modprobe libcomposite 2>/dev/null || true
mountpoint -q /sys/kernel/config || mount -t configfs none /sys/kernel/config 2>/dev/null || true

UDC="$(ls /sys/class/udc | head -n 1)"

if [[ ! -d "${GADGET_DIR}" ]]; then
  mkdir -p "${GADGET_DIR}"
  echo 0x1d6b > "${GADGET_DIR}/idVendor"   # Linux Foundation
  echo 0x0104 > "${GADGET_DIR}/idProduct"  # Multifunction Composite Gadget
  echo 0x0100 > "${GADGET_DIR}/bcdDevice"
  echo 0x0200 > "${GADGET_DIR}/bcdUSB"

  mkdir -p "${GADGET_DIR}/strings/0x409"
  echo "lavender-srv" > "${GADGET_DIR}/strings/0x409/serialnumber"
  echo "Xiaomi Redmi Note 7" > "${GADGET_DIR}/strings/0x409/manufacturer"
  echo "Lavender Home Server USB-SSH" > "${GADGET_DIR}/strings/0x409/product"

  # RNDIS (Windows/Linux) + ECM (macOS/Linux)
  mkdir -p "${GADGET_DIR}/configs/c.1/strings/0x409"
  echo "RNDIS+ECM Recovery Network" > "${GADGET_DIR}/configs/c.1/strings/0x409/configuration"
  echo 250 > "${GADGET_DIR}/configs/c.1/MaxPower"

  mkdir -p "${GADGET_DIR}/functions/rndis.usb0"
  echo "02:1a:11:00:42:01" > "${GADGET_DIR}/functions/rndis.usb0/host_addr"
  echo "02:1a:11:00:42:02" > "${GADGET_DIR}/functions/rndis.usb0/dev_addr"
  ln -sf "${GADGET_DIR}/functions/rndis.usb0" "${GADGET_DIR}/configs/c.1/"

  if mkdir -p "${GADGET_DIR}/functions/ecm.usb0" 2>/dev/null; then
    echo "02:1a:11:00:42:03" > "${GADGET_DIR}/functions/ecm.usb0/host_addr"
    echo "02:1a:11:00:42:04" > "${GADGET_DIR}/functions/ecm.usb0/dev_addr"
    mkdir -p "${GADGET_DIR}/configs/c.2/strings/0x409"
    echo "CDC ECM Recovery Network" > "${GADGET_DIR}/configs/c.2/strings/0x409/configuration"
    ln -sf "${GADGET_DIR}/functions/ecm.usb0" "${GADGET_DIR}/configs/c.2/"
  fi

  echo "${UDC}" > "${GADGET_DIR}/UDC"
fi

# Wait briefly for usb0 network interface
for _ in 1 2 3 4 5; do
  ip link show "${USB_IFACE}" >/dev/null 2>&1 && break
  sleep 0.5
done

if ip link show "${USB_IFACE}" >/dev/null 2>&1; then
  ip addr flush dev "${USB_IFACE}" || true
  ip addr add "${USB_IP}/24" dev "${USB_IFACE}"
  ip link set "${USB_IFACE}" up

  if [[ -f "${DNSMASQ_PID}" ]]; then
    kill "$(cat "${DNSMASQ_PID}")" 2>/dev/null || true
    rm -f "${DNSMASQ_PID}"
  fi
  if command -v dnsmasq >/dev/null 2>&1; then
    dnsmasq \
      --interface="${USB_IFACE}" \
      --bind-interfaces \
      --port=0 \
      --dhcp-range=172.16.42.10,172.16.42.50,255.255.255.0,12h \
      --dhcp-option=3 \
      --dhcp-option=6 \
      --pid-file="${DNSMASQ_PID}" \
      --dhcp-leasefile=/run/lavender-usb-dnsmasq.leases
  fi
  echo "[lavender-usb] Emergency USB-C SSH ready at ${USB_IP}"
fi
