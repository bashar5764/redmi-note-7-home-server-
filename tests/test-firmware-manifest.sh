#!/usr/bin/env bash
set -euo pipefail

# Verifies:
#   1. ZERO proprietary Qualcomm firmware blobs are committed anywhere in git/repo
#   2. All 4 droid-juicer TOML manifests (generic + tianma/shenchao/boe) exist and parse cleanly
#   3. All pre-staged Docker Compose stacks under overlay/opt/stacks/ are valid YAML with mem_limit

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

# 1. Zero proprietary firmware blobs in repository
BAD_BLOBS="$(find "${ROOT_DIR}" -path "${ROOT_DIR}/.git" -prune -o \
  -path "${ROOT_DIR}/build" -prune -o -path "${ROOT_DIR}/work" -prune -o -path "${ROOT_DIR}/out" -prune -o \
  -type f \( -name '*.mbn' -o -name '*.mdt' -o -name '*.tlv' -o -name 'firmware-5.bin*' -o -name 'board-2.bin*' -o -name 'crnv21.bin' \) -print)"

if [[ -n "${BAD_BLOBS}" ]]; then
  echo "  [FAIL] Proprietary firmware blobs detected in repo:" >&2
  echo "${BAD_BLOBS}" >&2
  exit 1
fi
echo "  [PASS] Zero proprietary Qualcomm firmware blobs in repository."

# 2. Validate droid-juicer configs for all 3 panel compatible strings + generic fallback
DJ_DIR="${ROOT_DIR}/overlay/usr/share/droid-juicer/configs"
for cfg in xiaomi,lavender.toml xiaomi,lavender-tianma.toml xiaomi,lavender-shenchao.toml xiaomi,lavender-boe.toml; do
  [[ -r "${DJ_DIR}/${cfg}" ]] || { echo "  [FAIL] Missing droid-juicer config: ${cfg}" >&2; exit 1; }
  python3 -c 'import tomllib,sys; data=tomllib.load(open(sys.argv[1],"rb")); assert "juicer" in data and len(data["juicer"]) >= 3' "${DJ_DIR}/${cfg}"
done
echo "  [PASS] All 4 droid-juicer TOML configs (generic + tianma/shenchao/boe) validated."

# 3. Validate all pre-staged Docker Compose YAML stacks
python3 - "${ROOT_DIR}/overlay/opt/stacks" <<'PY'
import glob, os, sys, yaml

stacks_root = sys.argv[1]
files = sorted(glob.glob(os.path.join(stacks_root, "*", "compose.yaml")))
assert len(files) >= 12, f"Expected >= 12 compose stacks, found {len(files)}"
for path in files:
    with open(path, "r", encoding="utf-8") as f:
        doc = yaml.safe_load(f)
    assert isinstance(doc, dict) and "services" in doc and doc["services"], f"Invalid compose: {path}"
    for svc_name, svc in doc["services"].items():
        assert "image" in svc, f"{path}:{svc_name} missing image"
        assert "mem_limit" in svc, f"{path}:{svc_name} missing mem_limit guardrail"
        assert "logging" in svc, f"{path}:{svc_name} missing eMMC logging cap"
print(f"  [PASS] All {len(files)} pre-staged ARM64 Docker Compose stacks passed YAML + guardrail checks.")
PY
