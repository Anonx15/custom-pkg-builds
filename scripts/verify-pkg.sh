#!/usr/bin/env bash
set -euo pipefail

# Post-build invariant verification gate for standalone pleamar Arch packages (.pkg.tar.zst).
# Fails loudly on ANY hardening, linkage, SBOM, packaging, or QEMU bdver2 execution failure.

if [[ "$#" -lt 1 ]]; then
  echo "usage: verify-pkg.sh <pleamar-*.pkg.tar.zst>" >&2
  exit 2
fi

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../config/target-flags.env
source "${ROOT_DIR}/config/target-flags.env"

TMP_ROOT="$(mktemp -d)"
trap 'rm -rf "${TMP_ROOT}"' EXIT

for pkg in "$@"; do
  [[ -f "${pkg}" ]] || {
    echo "FATAL: package archive not found: ${pkg}" >&2
    exit 1
  }
  echo "[verify] Extracting ${pkg}..."
  tar -I zstd -xf "${pkg}" -C "${TMP_ROOT}"
done

# 1. Verify expected packaging hygiene (standalone pleamar only)
test -x "${TMP_ROOT}/usr/bin/pleamar" || { echo "FATAL: /usr/bin/pleamar missing" >&2; exit 1; }
test -f "${TMP_ROOT}/usr/share/pleamar/examples/bar.plm" || { echo "FATAL: example bar.plm missing" >&2; exit 1; }
test -f "${TMP_ROOT}/usr/share/licenses/pleamar/LICENSE" || { echo "FATAL: LICENSE missing" >&2; exit 1; }
test -f "${TMP_ROOT}/usr/share/licenses/pleamar/THIRD-PARTY.md" || { echo "FATAL: THIRD-PARTY.md missing" >&2; exit 1; }

for legacy in pleamar-wm deriva-worker marea pleamar-session; do
  if [[ -e "${TMP_ROOT}/usr/bin/${legacy}" ]]; then
    echo "FATAL: unexpected legacy binary present: /usr/bin/${legacy}" >&2
    exit 1
  fi
done

# 2. Hardening + Linkage + Cargo-Auditable SBOM verification on every packaged ELF binary
ELFS=()
while IFS= read -r -d '' f; do
  if file -b "${f}" | grep -q "ELF 64-bit"; then
    ELFS+=("${f}")
  fi
done < <(find "${TMP_ROOT}/usr/bin" -maxdepth 2 -type f -print0)

[[ "${#ELFS[@]}" -gt 0 ]] || { echo "FATAL: no ELF binaries found in package" >&2; exit 1; }

for bin in "${ELFS[@]}"; do
  echo "[verify] Checking ELF hardening & linkage: ${bin#${TMP_ROOT}}"

  # PIE (ET_DYN)
  readelf -h "${bin}" | grep -qE 'Type:[[:space:]]+DYN' || {
    echo "FATAL: ${bin} is not PIE (ET_DYN)" >&2
    exit 1
  }

  # Full RELRO + BIND_NOW
  readelf -lW "${bin}" | grep -q 'GNU_RELRO' || {
    echo "FATAL: ${bin} missing GNU_RELRO" >&2
    exit 1
  }
  readelf -d "${bin}" | grep -qE '\(BIND_NOW\)|Flags:.*\bBIND_NOW\b|FLAGS_1.*NOW' || {
    echo "FATAL: ${bin} missing BIND_NOW (partial RELRO only)" >&2
    exit 1
  }

  # Non-executable GNU_STACK
  if readelf -lW "${bin}" | grep 'GNU_STACK' | grep -q 'RWE'; then
    echo "FATAL: ${bin} has executable GNU_STACK (RWE)" >&2
    exit 1
  fi

  # Packed relative relocations (RELR)
  readelf -d "${bin}" | grep -q 'RELR' || {
    echo "FATAL: ${bin} missing DT_RELR packed relative relocations" >&2
    exit 1
  }

  # Stack protector presence (from linked C/C++ crates: luau0-src, libmimalloc-sys)
  if ! nm -D "${bin}" 2>/dev/null | grep -q '__stack_chk_fail'; then
    echo "FATAL: ${bin} missing __stack_chk_fail reference (stack-protector missing)" >&2
    exit 1
  fi

  # cargo-auditable dependency section (.dep-v0)
  readelf -S "${bin}" | grep -q '\.dep-v0' || {
    echo "FATAL: ${bin} missing cargo-auditable .dep-v0 section" >&2
    exit 1
  }

  # Linkage hygiene
  if ldd "${bin}" | grep -q 'not found'; then
    echo "FATAL: ${bin} has unresolved shared library dependencies:" >&2
    ldd "${bin}" >&2
    exit 1
  fi

  if readelf -d "${bin}" | grep -qiE 'R(UN)?PATH.*(/home/|/build/|/tmp/)'; then
    echo "FATAL: ${bin} leaks build-directory RPATH/RUNPATH" >&2
    exit 1
  fi

  # RustSec binary audit (fails on vulnerabilities; warnings do not abort)
  if command -v cargo-audit >/dev/null 2>&1; then
    echo "[verify] Running cargo-audit bin on ${bin#${TMP_ROOT}}..."
    cargo audit bin "${bin}"
  fi
done

# 3. QEMU Piledriver (Opteron_G5 / bdver2) execution smoke checks
if command -v qemu-x86_64 >/dev/null 2>&1; then
  echo "[verify] Running QEMU (-cpu Opteron_G5) functional smoke tests..."
  export QEMU_LD_PREFIX="/"

  qemu-x86_64 -cpu Opteron_G5 "${TMP_ROOT}/usr/bin/pleamar" --version
  qemu-x86_64 -cpu Opteron_G5 "${TMP_ROOT}/usr/bin/pleamar" --grammar >/dev/null
  qemu-x86_64 -cpu Opteron_G5 "${TMP_ROOT}/usr/bin/pleamar" --docs reference >/dev/null
  qemu-x86_64 -cpu Opteron_G5 "${TMP_ROOT}/usr/bin/pleamar" --check "${TMP_ROOT}/usr/share/pleamar/examples/bar.plm"

  echo "[verify] QEMU Opteron_G5 smoke tests passed (zero SIGILL)."
else
  echo "FATAL: qemu-x86_64 is required for bdver2 execution verification" >&2
  exit 1
fi

echo "[verify] ALL PACKAGING, HARDENING & EXECUTION INVARIANTS PASSED."
