# shellcheck disable=SC2034,SC2154
pkgname=pleamar
pkgver=0.8.11
pkgrel=1
_commit=a9e3c9971d255f62c30ef199c997238dd58bc641
pkgdesc='Desktop shell language and runtime for Wayland (AMD FX-4320 build)'
arch=('x86_64')
url='https://github.com/k4ditano/pleamar'
license=('BSD-3-Clause')
depends=('glibc' 'libgcc' 'libstdc++' 'wayland' 'libxkbcommon' 'pam' 'fontconfig'
         'vulkan-icd-loader')
makedepends=('cargo' 'cargo-auditable' 'pkgconf')
checkdepends=('ttf-dejavu')
optdepends=('vulkan-radeon: Vulkan on AMD Radeon'
            'mesa: OpenGL fallback on AMD Radeon'
            'libglvnd: EGL and OpenGL dispatch for the fallback'
            'wireplumber: audio volume control with wpctl'
            'libpulse: audio volume control with pactl'
            'brightnessctl: brightness control'
            'iw: Wi-Fi details'
            'ffmpeg: video playback and probing')
options=('!lto' '!debug' 'strip')
source=("$pkgname-$pkgver.tar.gz::https://codeload.github.com/k4ditano/pleamar/tar.gz/refs/tags/v$pkgver")
sha256sums=('aec9b9455ec0e02414b277f2690838e4f48b3186449407f6761dceb29f827a78')
_target=x86_64-unknown-linux-gnu
_features=(--no-default-features --features 'luau,mimalloc')

prepare() {
  cd "$pkgname-$pkgver" || return
  cargo fetch --locked --target "$_target"
}

build() (
  cd "$pkgname-$pkgver" || exit
  unset RUSTFLAGS CARGO_ENCODED_RUSTFLAGS
  export CARGO_TARGET_X86_64_UNKNOWN_LINUX_GNU_RUSTFLAGS='-C target-cpu=x86-64-v2 -C target-feature=+avx,+fma,+f16c,+bmi1,+aes,+pclmulqdq,+lzcnt,+sse4a -C link-arg=-Wl,-z,pack-relative-relocs'
  export CARGO_PROFILE_RELEASE_OPT_LEVEL=2 CARGO_PROFILE_RELEASE_LTO=fat
  export CARGO_PROFILE_RELEASE_CODEGEN_UNITS=1 CARGO_INCREMENTAL=0
  local flags='-march=bdver2 -mprefer-vector-width=128 -mno-tbm -mno-xop -mno-fma4 -mno-lwp -O2 -fstack-protector-strong'
  export CFLAGS_x86_64_unknown_linux_gnu="${CFLAGS/-march=x86-64 -mtune=generic} $flags"
  export CXXFLAGS_x86_64_unknown_linux_gnu="${CXXFLAGS/-march=x86-64 -mtune=generic} $flags"
  cargo auditable build --frozen --release --target "$_target" "${_features[@]}"
)

check() (
  cd "$pkgname-$pkgver" || exit
  unset RUSTFLAGS CARGO_ENCODED_RUSTFLAGS
  export CARGO_TARGET_X86_64_UNKNOWN_LINUX_GNU_RUSTFLAGS='-C target-cpu=x86-64'
  export CARGO_PROFILE_RELEASE_OPT_LEVEL=2
  cargo test --frozen --release --target "$_target" --lib "${_features[@]}"
)

package() {
  cd "$pkgname-$pkgver" || return
  install -Dm755 "target/$_target/release/pleamar" "$pkgdir/usr/bin/pleamar"
  install -Dm644 LICENSE "$pkgdir/usr/share/licenses/pleamar/LICENSE"
  install -Dm644 THIRD-PARTY.md "$pkgdir/usr/share/doc/pleamar/THIRD-PARTY.md"
  install -Dm644 -t "$pkgdir/usr/share/pleamar/examples" examples/bar.{plm,luau}
  install -Dm644 examples/common/palette.plm "$pkgdir/usr/share/pleamar/examples/common/palette.plm"
}
