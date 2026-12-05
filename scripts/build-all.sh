#!/usr/bin/env bash
set -euo pipefail

# End-to-end deterministic build orchestrator for standalone pleamar on Arch Linux.
# Runs as a non-root user; used identically by GitHub Actions CI and local builds.

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../config/target-flags.env
source "${ROOT_DIR}/config/target-flags.env"
# shellcheck source=../config/upstream-pins.env
source "${ROOT_DIR}/config/upstream-pins.env"

WORK_DIR="${ROOT_DIR}/work"
OUT_DIR="${ROOT_DIR}/out"
REPO_DIR="${OUT_DIR}/repo"

rm -rf "${WORK_DIR}" "${OUT_DIR}"
mkdir -p "${WORK_DIR}" "${OUT_DIR}" "${REPO_DIR}"

export PLEAMAR_REV
export PLEAMAR_FLAGS_ENV="${ROOT_DIR}/config/target-flags.env"
export PLEAMAR_AUDIT_SCRIPT="${ROOT_DIR}/scripts/audit-deps.sh"
export PLEAMAR_ISA_SCRIPT="${ROOT_DIR}/scripts/verify-isa.sh"

# 1. Build standalone pleamar package via makepkg (--nodeps: CI installs makedepends/libs explicitly)
#    prepare() runs RustSec audit on Cargo.lock from the single makepkg clone.
echo "=== [1/3] Auditing, building, and testing pleamar package ==="
cp -r "${ROOT_DIR}/packages/pleamar" "${WORK_DIR}/pkg-pleamar"
(
  cd "${WORK_DIR}/pkg-pleamar"
  PKGDEST="${OUT_DIR}" makepkg -df --noconfirm
)
rm -rf "${WORK_DIR}"

# 2. Enforce post-build hardening, linkage, SBOM, and QEMU bdver2 smoke checks
echo "=== [2/3] Verifying built package ==="
shopt -s nullglob
PKGS=("${OUT_DIR}"/pleamar-*.pkg.tar.zst)
if [[ "${#PKGS[@]}" -ne 1 ]]; then
  echo "FATAL: expected exactly 1 built pleamar .pkg.tar.zst file, found ${#PKGS[@]}" >&2
  exit 1
fi

"${ROOT_DIR}/scripts/verify-pkg.sh" "${PKGS[@]}"

# 3. Generate pacman repository metadata (+ optional GPG signing) & dereference symlinks
echo "=== [3/3] Building pacman repository metadata ==="
cp -f "${PKGS[@]}" "${REPO_DIR}/"
repo-add "${REPO_DIR}/custom-fx4320.db.tar.zst" "${REPO_DIR}"/*.pkg.tar.zst

if [[ -n "${PACMAN_GPG_KEY_ID:-}" ]]; then
  echo "[repo] Signing package and repo database with GPG key ${PACMAN_GPG_KEY_ID}..."
  for f in "${REPO_DIR}"/*.pkg.tar.zst "${REPO_DIR}/custom-fx4320.db.tar.zst" "${REPO_DIR}/custom-fx4320.files.tar.zst"; do
    [[ -f "${f}" ]] || continue
    gpg --batch --yes --detach-sign --armor=false -u "${PACMAN_GPG_KEY_ID}" "${f}"
  done
fi

# Dereference repo-add symlinks (.db -> .db.tar.zst, .files -> .files.tar.zst) so GitHub Releases
# serves valid regular files for `pacman -Syu`.
for db_link in "${REPO_DIR}/custom-fx4320.db" "${REPO_DIR}/custom-fx4320.files"; do
  if [[ -L "${db_link}" ]]; then
    target="$(readlink -f "${db_link}")"
    rm -f "${db_link}"
    cp -f "${target}" "${db_link}"
    if [[ -f "${target}.sig" ]]; then
      cp -f "${target}.sig" "${db_link}.sig"
    fi
  fi
done

(
  cd "${OUT_DIR}"
  sha256sum *.pkg.tar.zst > SHA256SUMS
)

echo "=== Build & verification completed successfully ==="
ls -lh "${OUT_DIR}" "${REPO_DIR}"
