#!/usr/bin/env bash
set -euo pipefail

# Disassembly ISA & bdver2 invariant audit on unstripped ELF binaries (requires .symtab).
# Fails loudly if symbols were stripped, or if post-bdver2 instructions / unguarded %ymm appear.

if [[ "$#" -lt 1 ]]; then
  echo "usage: verify-isa.sh <unstripped-elf1> [unstripped-elf2 ...]" >&2
  exit 2
fi

for bin in "$@"; do
  [[ -f "${bin}" ]] || {
    echo "FATAL: ELF not found: ${bin}" >&2
    exit 1
  }
  echo "[isa] Auditing unstripped binary for bdver2 invariants: ${bin}"

  # Require .symtab so symbol-aware CPUID-dispatch filtering cannot silently degrade.
  if ! readelf -S "${bin}" | grep -q '\.symtab'; then
    echo "FATAL: ${bin} has no .symtab; run ISA audit on unstripped binary before strip." >&2
    exit 1
  fi

  python3 - "${bin}" <<'PY'
import re
import subprocess
import sys

bin_path = sys.argv[1]
proc = subprocess.Popen(
    ["objdump", "-d", "--demangle", bin_path],
    stdout=subprocess.PIPE,
    stderr=subprocess.PIPE,
    text=True,
)

# Instructions strictly absent on AMD FX-4320 (bdver2)
FORBIDDEN_MNEMONICS = re.compile(
    r"^\s*[0-9a-f]+:\s+(?:[0-9a-f]{2}\s)+\s*"
    r"(mulx|pext|pdep|bzhi|rorx|sarx|shlx|shrx|"
    r"adcx|adox|movbe|rdrand|rdseed|rdfsbase|rdgsbase|wrfsbase|wrgsbase|"
    r"sha1|sha256|vpermd|vpermq|vpermpd|vpermps|vpbroadcast|vpgather|vpmaskmov|"
    r"vpblendd|vpsrlvd|vpsravd|vpsllvd)\b"
)
FORBIDDEN_REGS = re.compile(r"%zmm\d+|%k[0-7]\b")
YMM_REG = re.compile(r"%ymm\d+")

# Only explicit runtime CPUID-dispatched kernels (e.g. zune_jpeg avx2, memchr avx2, rdrand)
# may contain AVX2/YMM/post-bdver2 instructions, guarded by is_x86_feature_detected!.
ALLOWED_DISPATCH_FN = re.compile(
    r"(avx2|avx512|bmi2|adx|sha_ni|rdrand|rdseed|vpclmulqdq|vaes|gfni|"
    r"std_detect::|is_x86_feature_detected|"
    r"(?:zune_jpeg|memchr|crc32fast|simd_adler32|zlib_rs|flate2|miniz_oxide|"
    r"sha2|blake3|getrandom|ahash|foldhash|ring)::.*(?:avx|sse|rdrand|rdseed|x86|x86_64|detect|hw))",
    re.IGNORECASE,
)

cur_fn = "<unknown>"
violations = []
assert proc.stdout is not None
for line in proc.stdout:
    if line.endswith(">:\n") and " <" in line:
        cur_fn = line.split("<", 1)[1].rsplit(">:", 1)[0]
        continue
    if FORBIDDEN_REGS.search(line):
        if not ALLOWED_DISPATCH_FN.search(cur_fn):
            violations.append((cur_fn, line.strip()))
    elif FORBIDDEN_MNEMONICS.match(line):
        if not ALLOWED_DISPATCH_FN.search(cur_fn):
            violations.append((cur_fn, line.strip()))
    elif YMM_REG.search(line):
        if not ALLOWED_DISPATCH_FN.search(cur_fn):
            violations.append((cur_fn, line.strip()))
    if len(violations) >= 25:
        break

proc.stdout.close()
rc = proc.wait()
if rc != 0:
    err = proc.stderr.read() if proc.stderr else ""
    raise SystemExit(f"FATAL: objdump failed on {bin_path}: {err}")

if violations:
    msg = "\n".join(f"  [{fn}] {insn}" for fn, insn in violations)
    raise SystemExit(
        f"FATAL: disallowed post-bdver2 ISA or unguarded %ymm instruction(s) in {bin_path}:\n{msg}"
    )
print(f"[isa] Clean: zero disallowed ISA or unguarded %ymm instructions in {bin_path}")
PY
done
