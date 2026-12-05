#!/usr/bin/env bash
# Install the delivered package in a fresh Arch userspace and smoke-test the
# actual packaged executable, including a limited Piledriver CPU model check.
set -Eeuo pipefail
umask 022

: "${GITHUB_WORKSPACE:?GITHUB_WORKSPACE is required}"
repo="$GITHUB_WORKSPACE"
# shellcheck source=packaging/build.env
source "$repo/packaging/build.env"

export TZ=UTC
export LC_ALL=C

pacman -Syu --noconfirm --needed \
    base-devel \
    ca-certificates \
    fontconfig \
    freetype2 \
    glibc \
    libglvnd \
    libxkbcommon \
    mesa \
    qemu-user-static \
    ttf-dejavu \
    util-linux \
    vulkan-icd-loader \
    vulkan-radeon \
    wayland

cd "$repo/dist"
sha256sum --check --strict SHA256SUMS

pkgfile=$(find . -maxdepth 1 -type f -name 'pleamar-*.pkg.tar.zst' -print -quit)
if [[ -z "$pkgfile" ]]; then
    echo "no pleamar package found in dist/" >&2
    exit 1
fi

pacman -U --noconfirm "$pkgfile"
pacman -Qk pleamar

version=$(pleamar --version)
printf '%s\n' "$version"
[[ "$version" == "pleamar $PLEAMAR_VERSION · language 0.15" ]]

scene=/usr/share/pleamar/scenes/hello.plm
native_check=$(pleamar --check "$scene" 2>&1)
printf '%s\n' "$native_check"
grep -q ': ok ·' <<<"$native_check"

# This catches accidental dynamic-link omissions that ldd can see. Libraries
# loaded lazily by wgpu/libloading are covered by the package dependencies.
if ldd /usr/bin/pleamar | grep -q 'not found'; then
    echo "pleamar has unresolved shared libraries" >&2
    exit 1
fi

qemu_version=$(qemu-x86_64-static -cpu bdver2 /usr/bin/pleamar --version)
printf 'qemu-bdver2: %s\n' "$qemu_version"
[[ "$qemu_version" == "$version" ]]

qemu_check=$(qemu-x86_64-static -cpu bdver2 /usr/bin/pleamar --check "$scene" 2>&1)
printf 'qemu-bdver2: %s\n' "$qemu_check"
grep -q ': ok ·' <<<"$qemu_check"

# Piledriver executes 256-bit AVX as two halves. Record compiler-generated YMM
# use for audit, but do not fail solely on its presence: dependencies such as
# zune-jpeg carry runtime-dispatched SIMD paths that are not selected on a CPU
# without the required feature. The build itself never globally enables AVX2.
ymm_count=$(objdump -d /usr/bin/pleamar | grep -c '%ymm' || true)
printf 'ymm_instruction_count=%s\n' "$ymm_count"

package_sha=$(sha256sum "$pkgfile" | cut -d' ' -f1)
{
    printf 'package=%s\n' "$(basename "$pkgfile")"
    printf 'package_sha256=%s\n' "$package_sha"
    printf 'native_version=%s\n' "$version"
    printf 'native_scene_check=passed\n'
    printf 'qemu_cpu=bdver2\n'
    printf 'qemu_version=passed\n'
    printf 'qemu_scene_check=passed\n'
    printf 'ymm_instruction_count=%s\n' "$ymm_count"
    printf 'ymm_note=runtime-dispatched dependency SIMD may be present; no global AVX2 target is enabled.\n'
    printf 'dynamic_library_check=passed\n'
    printf 'pacman_file_check=passed\n'
    printf 'note=QEMU is a limited compatibility smoke test, not an FX-4320/RX 470 benchmark.\n'
} > "$repo/dist/VERIFICATION.txt"

(
    cd "$repo/dist"
    sha256sum \
        "$(basename "$pkgfile")" \
        BUILD-INFO.txt \
        THIRD-PARTY-LICENSES.html \
        namcap.txt \
        VALIDATION.txt \
        VERIFICATION.txt > SHA256SUMS
)

printf '\nPackaged-binary verification passed.\n'
