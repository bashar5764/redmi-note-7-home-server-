#!/usr/bin/env bash
set -euo pipefail

# Master automated verification suite (`make test`).
# Runs inside Docker builder or host:
#   1. bash -n + shellcheck on all shell scripts
#   2. python3 -m py_compile on all Python scripts
#   3. Kernel fragment / Docker Moby config verification
#   4. Synthetic + real boot.img (Tianma/Shenchao/BOE) & vbmeta.img geometry validation
#   5. Zero-blobs-in-git + droid-juicer TOML manifest + compose YAML verification
#   6. UPS guard state-machine & secret-redaction unit tests
#   7. End-to-end POSIX mock-TWRP recovery zip harness (3 panels + FBE fallback + rollback)

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

echo "============================================================"
echo "  Lavender Home Server — Automated Verification Suite"
echo "============================================================"

echo "[1/7] Checking bash syntax (bash -n) & shellcheck..."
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

echo "[2/7] Checking Python syntax (py_compile)..."
PY_SCRIPTS=()
while IFS= read -r f; do
  PY_SCRIPTS+=("$f")
done < <(find "${ROOT_DIR}/scripts" "${ROOT_DIR}/tests" "${ROOT_DIR}/overlay" -type f -name '*.py' | sort)
for p in "${PY_SCRIPTS[@]}"; do
  python3 -m py_compile "$p"
done
echo "  [PASS] ${#PY_SCRIPTS[@]} Python scripts passed py_compile."

echo "[3/7] Verifying kernel config fragment (Docker/OCI + lavender hardware)..."
"${SCRIPT_DIR}/test-kernel-config.sh"

echo "[4/7] Verifying boot.img (v0) & vbmeta.img (AVB disabled) geometry..."
TMP_GEO="$(mktemp -d)"
trap 'rm -rf "${TMP_GEO}"' EXIT

# Create synthetic kernel + valid minimal FDT DTB + initrd to test packer even before full build
python3 - "${TMP_GEO}" <<'PY'
import gzip, os, struct, sys
d = sys.argv[1]
# Minimal valid DTB (magic 0xd00dfeed, totalsize 64 bytes)
dtb = struct.pack(">10I", 0xD00DFEED, 64, 40, 56, 40, 17, 16, 0, 0, 16).ljust(64, b"\x00")
with open(os.path.join(d, "sdm660-xiaomi-lavender-tianma.dtb"), "wb") as f: f.write(dtb)
with open(os.path.join(d, "sdm660-xiaomi-lavender-shenchao.dtb"), "wb") as f: f.write(dtb)
with open(os.path.join(d, "sdm660-xiaomi-lavender-boe.dtb"), "wb") as f: f.write(dtb)
with open(os.path.join(d, "Image"), "wb") as f: f.write(b"ARM64KERNEL" * 4096)
PY

"${ROOT_DIR}/scripts/build-bootimg.sh" \
  --kernel "${TMP_GEO}/Image" \
  --dtb-dir "${TMP_GEO}" \
  --minimal-initramfs \
  --out-dir "${TMP_GEO}/out"

python3 "${SCRIPT_DIR}/test-bootimg-geometry.py" \
  --vbmeta "${TMP_GEO}/out/vbmeta.img" \
  "${TMP_GEO}/out/boot-tianma.img" \
  "${TMP_GEO}/out/boot-shenchao.img" \
  "${TMP_GEO}/out/boot-boe.img"

# Also validate real built out/ images if present
if [[ -f "${ROOT_DIR}/out/boot-tianma.img" && -f "${ROOT_DIR}/out/vbmeta.img" ]]; then
  echo "  -> Also validating real built out/ boot images & vbmeta.img..."
  python3 "${SCRIPT_DIR}/test-bootimg-geometry.py" \
    --vbmeta "${ROOT_DIR}/out/vbmeta.img" \
    "${ROOT_DIR}/out/boot-tianma.img" \
    "${ROOT_DIR}/out/boot-shenchao.img" \
    "${ROOT_DIR}/out/boot-boe.img"
fi

echo "[5/7] Verifying firmware manifest, zero proprietary blobs, and Compose YAML..."
"${SCRIPT_DIR}/test-firmware-manifest.sh"

echo "[6/7] Running UPS anti-swelling guard & secret-redaction unit tests..."
python3 "${SCRIPT_DIR}/test-ups-guard.py"

echo "[7/7] Running POSIX mock-TWRP recovery zip harness (Tianma/Shenchao/BOE + rollback)..."
"${SCRIPT_DIR}/test-recovery-zips.sh"

echo "============================================================"
echo "  ALL AUTOMATED TESTS PASSED!"
echo "============================================================"
