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

set +e
makepkg --cleanbuild --nodeps --noconfirm --log 2>&1 | tee "$out/build.log"
build_status=${PIPESTATUS[0]}
set -e
if [[ "$build_status" -ne 0 ]]; then
    {
        printf '::group::Upstream failure diagnostics\n'
        grep -n -E 'FAILED|failures:|panicked at|SIGILL|Illegal instruction|ERROR:|error: test failed|test result:' \
            "$out/build.log" | tail -n 60 || true
        printf '\nLast 100 lines of the build log:\n'
        tail -n 100 "$out/build.log"
        printf '::endgroup::\n'
    } >&2
    exit "$build_status"
fi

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
    printf 'upstream_rust_tests=passed\n'
    printf 'upstream_test_binary=generic_x86-64-v1_unoptimized_system_allocator\n'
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
