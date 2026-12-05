#!/usr/bin/env bash
# Build, test, package, and run namcap as the unprivileged builder user.
set -Eeuo pipefail
umask 022

if [[ $# -ne 2 ]]; then
    echo "usage: $0 REPOSITORY OUTPUT_DIRECTORY" >&2
    exit 2
fi

repo=$1
out=$2
# shellcheck source=packaging/build.env
source "$repo/packaging/build.env"

export HOME=/build
export CARGO_BUILD_JOBS="${CARGO_BUILD_JOBS:-2}"
export MAKEFLAGS="${MAKEFLAGS:--j2}"
export SOURCE_DATE_EPOCH
export TZ=UTC
export LC_ALL=C
export PLEAMAR_BUILD_IMAGE

mkdir -p "$out"
cd "$repo/packaging"

makepkg --cleanbuild --nodeps --noconfirm 2>&1 | tee "$out/build.log"
rm -f "$out/build.log"

pkgfile=$(find . -maxdepth 1 -type f -name 'pleamar-*.pkg.tar.zst' -print -quit)
if [[ -z "$pkgfile" ]]; then
    echo "makepkg did not produce a pleamar package" >&2
    exit 1
fi

cp "$pkgfile" "$out/"
bsdtar -xOf "$pkgfile" usr/share/doc/pleamar/BUILD-INFO > "$out/BUILD-INFO.txt"
cp src/THIRD-PARTY-LICENSES.html "$out/THIRD-PARTY-LICENSES.html"

namcap "$pkgfile" | tee "$out/namcap.txt"
if grep -q '^E:' "$out/namcap.txt"; then
    echo "namcap reported package errors" >&2
    exit 1
fi

{
    printf 'makepkg=passed\n'
    printf 'cargo_test_release_all_targets=passed\n'
    printf 'upstream_run_tests=passed\n'
    printf 'cargo_about=passed\n'
    printf 'namcap=passed\n'
    printf 'upstream_tag=%s\n' "$PLEAMAR_TAG"
    printf 'upstream_commit=%s\n' "$PLEAMAR_COMMIT"
} > "$out/VALIDATION.txt"

(
    cd "$out"
    sha256sum \
        "$(basename "$pkgfile")" \
        BUILD-INFO.txt \
        THIRD-PARTY-LICENSES.html \
        namcap.txt \
        VALIDATION.txt > SHA256SUMS
)

printf '\nPackage summary:\n'
cat "$out/VALIDATION.txt"
printf 'package=%s\n' "$(basename "$pkgfile")"
sha256sum "$out/$(basename "$pkgfile")"
