#!/usr/bin/env bash
set -euo pipefail

# Applies sdm660-mainline PR #188 WCN3990 ath10k firmware feature bits (23, 24, 25)
# to Debian's firmware-atheros firmware-5.bin using community ath10k-fwencoder.
# Safe to run during rootfs build, on first boot, via lavender-doctor --fix, and via APT Post-Invoke.

FW_DIR="/usr/lib/firmware/ath10k/WCN3990/hw1.0"
ENCODER="/usr/local/lib/lavender/ath10k-fwencoder"
FEATURES="wowlan,mgmt-tx-by-ref,non-bmi,no-chan-stat-event,no-quiet-mode,passive-scan-5ghz"
STAMP_FILE="/var/lib/lavender/ath10k-fw-patched.sha256"

if [[ ! -x "${ENCODER}" ]]; then
  echo "[lavender-ath10k] ath10k-fwencoder not found at ${ENCODER}" >&2
  exit 1
fi

if [[ ! -d "${FW_DIR}" ]]; then
  echo "[lavender-ath10k] ${FW_DIR} not found (is firmware-atheros installed?)" >&2
  exit 0
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "${TMP_DIR}"' EXIT

RAW_BIN="${TMP_DIR}/firmware-5.bin"
SRC_MODE=""
SRC_PATH=""

if [[ -f "${FW_DIR}/firmware-5.bin" ]]; then
  SRC_MODE="raw"
  SRC_PATH="${FW_DIR}/firmware-5.bin"
  cp -f "${SRC_PATH}" "${RAW_BIN}"
elif [[ -f "${FW_DIR}/firmware-5.bin.zst" ]]; then
  SRC_MODE="zst"
  SRC_PATH="${FW_DIR}/firmware-5.bin.zst"
  zstd -d -f -q "${SRC_PATH}" -o "${RAW_BIN}"
elif [[ -f "${FW_DIR}/firmware-5.bin.xz" ]]; then
  SRC_MODE="xz"
  SRC_PATH="${FW_DIR}/firmware-5.bin.xz"
  xz -dc "${SRC_PATH}" > "${RAW_BIN}"
else
  echo "[lavender-ath10k] No firmware-5.bin(.zst/.xz) found in ${FW_DIR}" >&2
  exit 0
fi

python3 "${ENCODER}" --modify --features="${FEATURES}" "${RAW_BIN}"

case "${SRC_MODE}" in
  raw)
    install -m 0644 "${RAW_BIN}" "${FW_DIR}/firmware-5.bin"
    ;;
  zst)
    zstd -f -q "${RAW_BIN}" -o "${FW_DIR}/firmware-5.bin.zst"
    chmod 0644 "${FW_DIR}/firmware-5.bin.zst"
    ;;
  xz)
    xz -c "${RAW_BIN}" > "${FW_DIR}/firmware-5.bin.xz"
    chmod 0644 "${FW_DIR}/firmware-5.bin.xz"
    ;;
esac

mkdir -p /var/lib/lavender
sha256sum "${SRC_PATH}" > "${STAMP_FILE}"
echo "[lavender-ath10k] Encoded WCN3990 PR #188 features (${FEATURES}) into ${SRC_PATH}"
