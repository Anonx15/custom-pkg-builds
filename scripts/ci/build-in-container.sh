#!/usr/bin/env bash
# Run inside the pinned Arch container created by .github/workflows/build.yml.
set -Eeuo pipefail
umask 022

: "${GITHUB_WORKSPACE:?GITHUB_WORKSPACE is required}"
: "${GITHUB_SHA:?GITHUB_SHA is required}"

repo="$GITHUB_WORKSPACE"
# shellcheck source=packaging/build.env
source "$repo/packaging/build.env"

export PLEAMAR_BUILD_IMAGE="${PLEAMAR_BUILD_IMAGE:-${ARCH_IMAGE:-unknown}}"
export CARGO_BUILD_JOBS="${CARGO_BUILD_JOBS:-2}"
export MAKEFLAGS="${MAKEFLAGS:--j2}"
export SOURCE_DATE_EPOCH
export TZ=UTC
export LC_ALL=C

pacman -Syu --noconfirm --needed \
    base-devel \
    ca-certificates \
    clang \
    cmake \
    cargo-about \
    curl \
    expat \
    fontconfig \
    freetype2 \
    git \
    libarchive \
    libx11 \
    libxkbcommon \
    libxrandr \
    libxrender \
    lld \
    namcap \
    ninja \
    pkgconf \
    rust \
    ttf-dejavu \
    util-linux \
    vulkan-headers \
    vulkan-icd-loader \
    wayland

if ! id builder >/dev/null 2>&1; then
    useradd --create-home --user-group --home-dir /build --shell /bin/bash builder
fi
install -d -m 0755 -o builder -g builder /build /build/work /build/output
install -d -m 0755 -o builder -g builder /build/work/repo

# Do not copy credentials, local research, or previous package output into the
# unprivileged build tree.
tar \
    --exclude='./.git' \
    --exclude='./.cache' \
    --exclude='./dist' \
    --exclude='./packaging/src' \
    --exclude='./packaging/pkg' \
    -C "$repo" -cf - . | tar -C /build/work/repo -xf -
chown -R builder:builder /build/work/repo

set +e
runuser --preserve-environment -u builder -- \
    env HOME=/build USER=builder LOGNAME=builder \
    bash /build/work/repo/scripts/ci/build-as-builder.sh \
        /build/work/repo /build/output
build_status=$?
set -e

install -d -m 0755 "$repo/dist"
cp -a /build/output/. "$repo/dist/"
chmod -R a+rX "$repo/dist"

if [[ "$build_status" -ne 0 ]]; then
    if compgen -G '/build/work/repo/packaging/src/pleamar-*.log' >/dev/null; then
        cat /build/work/repo/packaging/src/pleamar-*.log > /build/output/function-logs.txt
    fi
    log=/build/output/build.log
    if [[ -f "$log" ]]; then
        tail -n 160 "$log" > "$repo/dist/build-failure-tail.txt"
        {
            cat /build/output/function-logs.txt 2>/dev/null || true
            tail -n 1000 "$log"
        } > "$repo/dist/build-failure-diagnostics.txt"
        {
            printf '::group::Per-function failure diagnostics\n'
            grep -n -E 'FAILED|failures:|panicked at|SIGILL|Illegal instruction|ERROR:|error: test failed|test result:' \
                "$repo/dist/build-failure-diagnostics.txt" | tail -n 80 || true
            printf '::endgroup::\n'
        } >&2
        printf '::error title=pleamar build failed::%s\n' \
            "$(tail -n 60 "$log" | tr '\n' ' ')" >&2
        if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
            {
                printf '## pleamar build failed\n\n```text\n'
                tail -n 160 "$log"
                printf '\n```\n'
            } >> "$GITHUB_STEP_SUMMARY"
        fi
    fi
    exit "$build_status"
fi

printf '\nBuilt artifacts:\n'
find "$repo/dist" -maxdepth 1 -type f -printf '%f\n' | LC_ALL=C sort
