#!/usr/bin/env bash
set -euo pipefail

# Supply-chain & RustSec dependency audit gate.
# Fails loudly on unignored security advisories or yanked/corrupted lockfiles.

if ! command -v cargo-audit >/dev/null 2>&1 && ! cargo audit --version >/dev/null 2>&1; then
  echo "FATAL: cargo-audit is required but not installed" >&2
  exit 1
fi

IGNORE_ARGS=()
if [[ -n "${CARGO_AUDIT_IGNORE:-}" ]]; then
  for adv in ${CARGO_AUDIT_IGNORE}; do
    IGNORE_ARGS+=(--ignore "${adv}")
  done
fi

for lockfile in "$@"; do
  [[ -f "${lockfile}" ]] || {
    echo "FATAL: lockfile not found: ${lockfile}" >&2
    exit 1
  }
  echo "[audit] Checking ${lockfile}..."
  cargo audit --file "${lockfile}" "${IGNORE_ARGS[@]}"
done

echo "[audit] All lockfiles passed RustSec audit."
