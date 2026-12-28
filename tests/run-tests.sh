#!/usr/bin/env bash
set -euo pipefail

# Master automated verification suite (`make test`).
# Covers BOTH Dedicated Internal eMMC Edition AND Dual-Boot MicroSD Edition.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

echo "============================================================"
echo "  Lavender Home Server — Automated Verification Suite"
echo "============================================================"

echo "[1/8] Checking bash syntax (bash -n) & shellcheck..."
BASH_SCRIPTS=()
while IFS= read -r f; do
  BASH_SCRIPTS+=("$f")
done < <(
  find "${ROOT_DIR}/scripts" "${ROOT_DIR}/tests" "${ROOT_DIR}/installer" "${ROOT_DIR}/docker" \
    "${ROOT_DIR}/overlay/usr/bin" "${ROOT_DIR}/overlay/usr/lib/lavender" \
    -type f \( -name '*.sh' -o -name 'lavender-*' \) ! -name '*.py' | sort
)

for s in "${BASH_SCRIPTS[@]}"; do
  bash -n "$s"
done
if command -v shellcheck >/dev/null 2>&1; then
  shellcheck -x -S warning "${BASH_SCRIPTS[@]}"
fi
echo "  [PASS] ${#BASH_SCRIPTS[@]} shell scripts passed bash -n & shellcheck."

echo "[2/8] Checking Python syntax (py_compile)..."
PY_SCRIPTS=()
while IFS= read -r f; do
  PY_SCRIPTS+=("$f")
done < <(find "${ROOT_DIR}/scripts" "${ROOT_DIR}/tests" "${ROOT_DIR}/overlay" -type f -name '*.py' | sort)
for p in "${PY_SCRIPTS[@]}"; do
  python3 -m py_compile "$p"
done
echo "  [PASS] ${#PY_SCRIPTS[@]} Python scripts passed py_compile."

echo "[3/8] Verifying kernel config fragment (Docker/OCI + lavender hardware)..."
"${SCRIPT_DIR}/test-kernel-config.sh"

echo "[4/8] Verifying boot.img (eMMC + Dual-Boot SD) & vbmeta.img geometry..."
TMP_GEO="$(mktemp -d)"
trap 'rm -rf "${TMP_GEO}"' EXIT

python3 - "${TMP_GEO}" <<'PY'
import os, struct, sys
d = sys.argv[1]
dtb = struct.pack(">10I", 0xD00DFEED, 64, 40, 56, 40, 17, 16, 0, 0, 16).ljust(64, b"\x00")
with open(os.path.join(d, "sdm660-xiaomi-lavender-tianma.dtb"), "wb") as f: f.write(dtb)
with open(os.path.join(d, "sdm660-xiaomi-lavender-shenchao.dtb"), "wb") as f: f.write(dtb)
with open(os.path.join(d, "sdm660-xiaomi-lavender-boe.dtb"), "wb") as f: f.write(dtb)
with open(os.path.join(d, "Image"), "wb") as f: f.write(b"ARM64KERNEL" * 4096)
PY

"${ROOT_DIR}/scripts/build-bootimg.sh" \
  --edition emmc --kernel "${TMP_GEO}/Image" --dtb-dir "${TMP_GEO}" --minimal-initramfs --out-dir "${TMP_GEO}/out-emmc"
python3 "${SCRIPT_DIR}/test-bootimg-geometry.py" \
  --vbmeta "${TMP_GEO}/out-emmc/vbmeta.img" --expected-label LAVENDER_SRV \
  "${TMP_GEO}/out-emmc/boot-tianma.img" "${TMP_GEO}/out-emmc/boot-shenchao.img" "${TMP_GEO}/out-emmc/boot-boe.img"

"${ROOT_DIR}/scripts/build-bootimg.sh" \
  --edition dualboot-sd --kernel "${TMP_GEO}/Image" --dtb-dir "${TMP_GEO}" --minimal-initramfs --out-dir "${TMP_GEO}/out-sd"
python3 "${SCRIPT_DIR}/test-bootimg-geometry.py" \
  --vbmeta "${TMP_GEO}/out-sd/vbmeta.img" --expected-label LAVENDER_SD \
  "${TMP_GEO}/out-sd/boot-sd-tianma.img" "${TMP_GEO}/out-sd/boot-sd-shenchao.img" "${TMP_GEO}/out-sd/boot-sd-boe.img"

if [[ -f "${ROOT_DIR}/out/boot-tianma.img" && -f "${ROOT_DIR}/out/vbmeta.img" ]]; then
  echo "  -> Validating real built eMMC boot images..."
  python3 "${SCRIPT_DIR}/test-bootimg-geometry.py" \
    --vbmeta "${ROOT_DIR}/out/vbmeta.img" --expected-label LAVENDER_SRV \
    "${ROOT_DIR}/out/boot-tianma.img" "${ROOT_DIR}/out/boot-shenchao.img" "${ROOT_DIR}/out/boot-boe.img"
fi
if [[ -f "${ROOT_DIR}/out/boot-sd-tianma.img" && -f "${ROOT_DIR}/out/vbmeta.img" ]]; then
  echo "  -> Validating real built Dual-Boot SD boot images..."
  python3 "${SCRIPT_DIR}/test-bootimg-geometry.py" \
    --vbmeta "${ROOT_DIR}/out/vbmeta.img" --expected-label LAVENDER_SD \
    "${ROOT_DIR}/out/boot-sd-tianma.img" "${ROOT_DIR}/out/boot-sd-shenchao.img" "${ROOT_DIR}/out/boot-sd-boe.img"
fi

echo "[5/8] Verifying firmware manifest, zero proprietary blobs, and Compose YAML..."
"${SCRIPT_DIR}/test-firmware-manifest.sh"

echo "[6/8] Running UPS anti-swelling guard & secret-redaction unit tests..."
python3 "${SCRIPT_DIR}/test-ups-guard.py"

echo "[7/8] Running POSIX mock-TWRP harness (Dedicated eMMC Edition)..."
"${SCRIPT_DIR}/test-recovery-zips.sh"

echo "[8/8] Running POSIX mock-TWRP harness (Dual-Boot MicroSD Edition + MBR packer)..."
"${SCRIPT_DIR}/test-dualboot-zips.sh"

echo "============================================================"
echo "  ALL AUTOMATED TESTS PASSED (BOTH EDITIONS)!"
echo "============================================================"
