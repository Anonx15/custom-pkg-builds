# Build and delivery notes

## Scope and target

This repository packages the upstream `pleamar` binary, unmodified, for one
machine: Arch Linux x86_64, AMD FX-4320, Radeon RX 470, Hyprland. It deliberately
does not package `pleamar-wm`, Marea, an installer, a compositor, drivers, fonts,
or services.

The package installs:

- `/usr/bin/pleamar`
- `/usr/share/pleamar/scenes/hello.plm`
- upstream documentation and license notices under `/usr/share/doc/pleamar/`
  and `/usr/share/licenses/pleamar/`

There is no default scene. Pleamar's normal invocation is a scene path; the
included `hello.plm` is only a small smoke-test window.

## Pinned inputs

| Input | Value |
| --- | --- |
| Upstream | `k4ditano/pleamar` |
| Tag | `v0.8.8` |
| Commit | `1b223293e8a75026856283fbd2b76eca530ce7a5` |
| Source archive SHA-256 | `c00d4bfe1eb44d4f0b616779855d54a86964682c6247be9e1b037b4a77b72db1` |
| `Cargo.lock` SHA-256 | `665f0efb59cdbcb5a410fbd6e68c57e4c6a9e80cfa33eced5a07263f08fb33e2` |
| `SOURCE_DATE_EPOCH` | `1796494844` |
| Arch build image | `archlinux:base-devel@sha256:25f10772416c8021a1a6bbdc2598c76b71645cc405335b52c02d13bdf37059a3` |

`packaging/build.env` is the human-readable input manifest. The PKGBUILD repeats
the values it needs so it remains a normal, self-contained Arch build recipe.
`scripts/check-repo.py` rejects drift between the two and verifies every local
package-source checksum.

The workflow pins all third-party Actions to full commit SHAs. The actionlint
binary used by lint is also versioned and SHA-256 checked.

## Why an Arch container and makepkg

Pleamar links against Arch's glibc and loads Arch's Wayland, fontconfig,
Vulkan/EGL/GLES, xkbcommon, Mesa, and RADV libraries. Building in the official
Arch `base-devel` image keeps the ABI aligned with the workstation and makes the
result a normal pacman package.

`makepkg` supplies Arch's compiler flags, package metadata, fakeroot ownership,
and deterministic package timestamps. The build runs as an unprivileged
`builder` user; only package installation and container setup run as root.

Cargo dependencies are fetched once with `cargo fetch --locked`, then every
compile, test, and license scan runs with Cargo's offline/frozen mode. No
upstream source patches are applied.

## CPU code generation

The FX-4320 is Piledriver (`bdver2`). It has AVX, FMA, BMI1, and BMI2 but not
AVX2. The package therefore uses:

```text
-C target-cpu=bdver2 -C target-feature=-avx
-march=bdver2 -mno-avx
```

Piledriver executes 256-bit AVX as two 128-bit halves. A measured LLVM
multiply-add regression on `bdver2` was about 3.4x; preferring 128-bit vectors
fixed it, but that fix is not available through a stable rustc flag in the
toolchain used here. Rather than rely on an unproven `-C llvm-args` workaround,
the default avoids compiler-generated 256-bit AVX. CI disassembles the packaged
binary and records its `%ymm` count. That count is informational rather than a
hard failure because dependencies such as `zune-jpeg` contain explicitly
runtime-dispatched SIMD paths; those paths are not selected when the CPU lacks
the required feature.

This is a conservative default, not a claim that the final workload has been
benchmarked on the user's CPU. Supported BDVER2 features such as SSE4.2, BMI1,
BMI2, AES, PCLMULQDQ, ABM, and FMA remain governed by the compiler's dependency
rules; AVX2 and Zen/x86-64-v3 tuning are never requested.

The official Arch packages used as dependencies remain generic x86_64 builds.
They are appropriate for the FX-4320; no x86-64-v3 repository is used.

## Optimization and hardening

The release binary uses:

- fat LTO and one Rust codegen unit;
- Clang and LLD;
- `panic=abort` for the shipped binary (tests still use the test harness);
- stripped symbols and no separate debug package;
- full RELRO and immediate binding;
- `--as-needed`;
- path remapping for source, Cargo registry, and panic paths;
- fixed `SOURCE_DATE_EPOCH`, UTC, and C locale.

These settings favor the small, mostly single-machine deployment. Build time
and CI minutes are accepted costs. Two Cargo jobs are used by default to avoid
memory pressure; `CARGO_BUILD_JOBS` can raise that on a larger runner.

## Native dependencies and runtime policy

Build-only packages include Rust, Clang/LLD, CMake/Ninja, pkgconf, Wayland,
xkbcommon, X11/XCB-related development files needed by transitive native checks,
fontconfig/freetype2, PAM, Vulkan headers/loader, and `cargo-about`.

Runtime dependencies are intentionally narrow:

- `glibc`, `gcc-libs`
- `wayland`, `libxkbcommon`
- `fontconfig`, `freetype2`, `pam`
- `libglvnd`, `mesa`
- `vulkan-icd-loader`, `vulkan-radeon`

Pleamar uses dynamic loading for Vulkan and GL fallback, so `ldd` alone cannot
prove every runtime library is present. The explicit package dependencies cover
those paths. RADV is a dependency because this package targets the RX 470;
`linux-firmware` and the kernel's `amdgpu` driver remain system responsibilities.

Optional integrations are not forced onto the minimal system:

- `pipewire` / `wireplumber` for audio and microphone features;
- `brightnessctl` for backlight control;
- `ffmpeg` for video export from `--film`;
- `ttf-dejavu` only when no system fonts are configured;
- Hyprland itself, which the workstation already provides.

## Validation performed by CI

### Build job

- repository/input consistency checks;
- ShellCheck, `bash -n`, and actionlint;
- source archive and `Cargo.lock` checksum verification;
- `cargo build --release --frozen --bin pleamar`;
- `cargo test --release --frozen --all-targets`;
- upstream `run-tests.sh`, including all scene, documentation, grammar, LSP
  vocabulary, and editor-highlighting checks;
- `cargo-about` report generation with `--fail`;
- `makepkg` and `namcap`.

### Fresh-userspace verification job

The package is installed with pacman into a new Arch container, not run from
the build tree. CI checks:

- `SHA256SUMS`;
- `pacman -Qk pleamar`;
- exact `pleamar --version` output;
- `pleamar --check` on the installed example scene;
- unresolved `ldd` entries;
- the same version and scene check under `qemu-x86_64-static -cpu bdver2`;
- the packaged ELF's `%ymm` count, recorded for audit (runtime-dispatched
  dependency SIMD can make it nonzero).

QEMU user mode exposes a `bdver2` CPU model, which can catch accidental use of
instructions outside the intended target on the exercised paths. It does not
model Piledriver performance, the RX 470, RADV behavior, Hyprland protocols, or
real-world frame pacing.

### Attestation and final artifact

Only after build and fresh-userspace verification pass does the attest job run.
It uses `actions/attest` with `subject-checksums: dist/SHA256SUMS`, so the
package, build information, license report, and verification report are all
subjects of one signed SLSA v1 provenance statement. The Sigstore bundle is
added to the final artifact and its checksum is appended to `SHA256SUMS`.

The attestation proves which repository workflow produced the bytes. It does
not prove that the code has no vulnerabilities or that the hardware benchmark
has been completed.

## Verify a delivery

Online verification, using a current GitHub CLI:

```bash
sha256sum --check --strict SHA256SUMS
gh attestation verify pleamar-0.8.8-1-x86_64.pkg.tar.zst \
  --repo Anonx15/custom-pkg-builds \
  --signer-workflow Anonx15/custom-pkg-builds/.github/workflows/build.yml
```

The bundle is also included for offline verification. On an online machine,
fetch the trust root once:

```bash
gh attestation trusted-root > trusted_root.jsonl
```

Then verify without contacting GitHub's attestation API:

```bash
gh attestation verify pleamar-0.8.8-1-x86_64.pkg.tar.zst \
  --repo Anonx15/custom-pkg-builds \
  --bundle pleamar-attestation.json \
  --custom-trusted-root trusted_root.jsonl
```

Offline verification checks the repository name recorded in the certificate,
not whether that name still belongs to the same repository today. For the
strongest identity check, use the online command or compare the certificate's
`sourceRepositoryIdentifier` with the repository ID from
`gh api repos/Anonx15/custom-pkg-builds --jq .id`.

## Reproducibility boundary

Pinned and checked:

- upstream tag, commit, source archive, and lockfile;
- all Actions and the Arch container digest;
- Cargo flags, native flags, locale, timezone, and source epoch;
- package source files and their checksums.

Recorded rather than pinned:

- the rolling Arch package set;
- the rolling Rust/Clang/LLD toolchain;
- `cargo-about` and `namcap` versions from Arch.

A future rebuild can therefore produce different bytes when those rolling
inputs change. `BUILD-INFO.txt` records the exact toolchain and workflow run so
such a difference is explainable. Achieving bit-for-bit reproducibility across
time would require a separate immutable toolchain distribution and is not part
of this personal rolling-Arch package.

## Updating upstream

1. Choose a new upstream tag and record its commit and release/source epoch.
2. Download the codeload archive and verify its SHA-256.
3. Extract it, verify the new `Cargo.lock` SHA-256, and review the manifest,
   license inventory, runtime commands, and minimum Rust version.
4. Update `packaging/build.env`, `packaging/PKGBUILD`, the workflow's
   `PLEAMAR_VERSION`, and the README delivery name.
5. If the language version changes, update `hello.plm` and the exact version
   assertion in `scripts/ci/verify-package.sh`.
6. Run `make check`, push the update branch, and review the complete Actions
   run before merging.

Do not loosen the source or lockfile checks to work around an upstream change.

## Piledriver codegen benchmark

The CI checks cannot answer which of three codegen choices is fastest on the
real FX-4320. Run this optional benchmark on the workstation before changing the
default. It needs Arch build tools and `time`; it does not install the resulting
binaries.

```bash
sudo pacman -S --needed rust clang lld cmake ninja pkgconf git \
  wayland libxkbcommon fontconfig freetype2 expat vulkan-headers \
  vulkan-icd-loader mesa vulkan-radeon time

work=$(mktemp -d)
cd "$work"
curl -L --fail \
  https://codeload.github.com/k4ditano/pleamar/tar.gz/refs/tags/v0.8.8 \
  -o source.tar.gz
printf '%s  %s\n' \
  c00d4bfe1eb44d4f0b616779855d54a86964682c6247be9e1b037b4a77b72db1 \
  source.tar.gz | sha256sum --check --strict -
tar -xzf source.tar.gz
cd pleamar-0.8.8
cargo fetch --locked
```

Build three variants with the same release profile and a CPU-heavy scene:

```bash
common='-C linker=clang -C link-arg=-fuse-ld=lld -C codegen-units=1'
export CARGO_PROFILE_RELEASE_LTO=fat
export CARGO_PROFILE_RELEASE_CODEGEN_UNITS=1
export CARGO_PROFILE_RELEASE_PANIC=abort
export CARGO_INCREMENTAL=0
export CC=clang CXX=clang++

for variant in bdver2 bdver2-noavx generic; do
  case "$variant" in
    bdver2)      flags='-C target-cpu=bdver2' ;;
    bdver2-noavx) flags='-C target-cpu=bdver2 -C target-feature=-avx' ;;
    generic)     flags='-C target-cpu=x86-64' ;;
  esac
  CARGO_TARGET_DIR="$work/target-$variant" \
  RUSTFLAGS="$common $flags" \
    cargo build --release --frozen --bin pleamar

  rm -rf "$work/film-$variant"
  /usr/bin/time -f "$variant real=%e user=%U sys=%S maxrss=%M" \
    "$work/target-$variant/release/pleamar" \
    --film "$work/film-$variant" --fps 60 --seconds 10 \
    examples/figures.plm
done
```

Repeat each measurement several times with the machine idle, the same display
state, and the same RADV device. Also test your real shell/bar scene, because
text layout, image decoding, geometry, and GPU submission have different
bottlenecks. Keep `bdver2-noavx` unless the real measurements show a clear,
repeatable win for another variant.
