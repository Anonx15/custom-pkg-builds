# custom-pkg-builds

A clean, single-purpose package repository for **standalone
[pleamar](https://github.com/k4ditano/pleamar)** on one Arch Linux x86_64
workstation:

- AMD **FX-4320** (Piledriver / `bdver2`, AVX/FMA, no AVX2)
- HIS Radeon **RX 470** (Polaris, `amdgpu` + Mesa RADV)
- **Hyprland**, with pleamar used as a shell/bar

This repository builds `pleamar` only. It does **not** build or install
`pleamar-wm`, `marea-plm`, Marea, a compositor replacement, GPU drivers, or a
background service.

The repository's own build files are
[MIT licensed](LICENSE). Shipped pleamar binaries remain under upstream's
BSD-3-Clause license, and the package contains the upstream license, inventory,
and a generated full third-party license report.

## What CI delivers

The [build workflow](.github/workflows/build.yml) uses the pinned official Arch
`base-devel` image and `makepkg`. It:

1. lints the shell scripts, workflow, and pinned input manifest;
2. downloads the checksummed pleamar `v0.8.8` source archive;
3. verifies the pinned `Cargo.lock`;
4. builds with Piledriver-specific, no-256-bit-AVX code generation;
5. runs `cargo test --release --all-targets` and upstream's `run-tests.sh`;
6. generates full third-party license notices with `cargo-about`;
7. creates and analyzes a normal Arch package with `namcap`;
8. installs that package in a fresh Arch userspace and checks the packaged
   executable, scene, dynamic libraries, YMM usage, and a QEMU `bdver2` CPU model;
9. attests the package and supporting files with GitHub's keyless Sigstore
   provenance and publishes one downloadable artifact.

The final artifact is named `pleamar-0.8.8-x86_64`. It contains:

- `pleamar-0.8.8-1-x86_64.pkg.tar.zst`
- `SHA256SUMS`
- `BUILD-INFO.txt`
- `THIRD-PARTY-LICENSES.html`
- `VALIDATION.txt`
- `VERIFICATION.txt`
- `namcap.txt`
- `pleamar-attestation.json`

Build and test logs remain on the workflow run. The intermediate build and
verification artifacts expire after one day; the final delivery artifact is
retained for 90 days.

## Merge, install, and update

The pull request is intentionally left **unmerged**. Review the Actions run and
merge it only when you are satisfied.

After merging, find the latest successful run on `main` and download its final
artifact. These commands use GitHub CLI:

```bash
run_id=$(gh run list \
  --repo Anonx15/custom-pkg-builds \
  --workflow build.yml \
  --branch main \
  --status success \
  --limit 1 \
  --json databaseId \
  --jq '.[0].databaseId')

mkdir -p ~/Downloads/pleamar
gh run download "$run_id" \
  --repo Anonx15/custom-pkg-builds \
  --name pleamar-0.8.8-x86_64 \
  --dir ~/Downloads/pleamar
cd ~/Downloads/pleamar
```

Verify the checksums and provenance, then install with pacman:

```bash
sha256sum --check --strict SHA256SUMS

gh attestation verify pleamar-0.8.8-1-x86_64.pkg.tar.zst \
  --repo Anonx15/custom-pkg-builds \
  --signer-workflow Anonx15/custom-pkg-builds/.github/workflows/build.yml

sudo pacman -U ./pleamar-0.8.8-1-x86_64.pkg.tar.zst
pleamar --version
pleamar --check /usr/share/pleamar/scenes/hello.plm
```

To update, repeat the same download, verification, and `pacman -U` steps after a
new successful `main` build. This is a local package, not a configured pacman
repository, so `pacman -Syu` alone will not update it.

If GitHub CLI is too old for `gh attestation`, update it first:

```bash
sudo pacman -Syu github-cli
```

## Run it

Pleamar is scene-driven and has no default shell scene. A minimal standalone
example is included:

```bash
pleamar /usr/share/pleamar/scenes/hello.plm
```

The example opens a small window and its close button quits pleamar. Your own
Hyprland shell/bar scenes belong in your normal user configuration, not in this
package.

Vulkan/RADV is preferred. If graphics initialization needs the OpenGL fallback:

```bash
PLEAMAR_BACKEND=gl pleamar /usr/share/pleamar/scenes/hello.plm
```

The package uses Arch's normal `amdgpu`, Mesa, RADV, Vulkan loader, and
`linux-firmware` stack. It does not bundle or replace them.

## Build policy

- **Source:** upstream tag and commit are pinned; archive and lockfile hashes are
  checked before compilation.
- **CPU:** `-C target-cpu=bdver2 -C target-feature=-avx`. Piledriver's 256-bit
  AVX is split into two halves and measured LLVM code generation regressed
  heavily; the package avoids compiler-generated 256-bit AVX while retaining
  supported BDVER2 ISA features. Dependency SIMD that is explicitly selected at
  runtime may still be present. No `-march=native`, AVX2 target, Zen tuning,
  or x86-64-v3.
- **Link/optimization:** Clang/LLD, fat LTO, one codegen unit, panic abort in the
  release binary, stripped symbols, RELRO/NOW, and path remapping.
- **Runtime dependencies:** Wayland, xkbcommon, fontconfig/freetype2, PAM,
  GL/Vulkan loaders, Mesa, and RADV. PipeWire, brightness control, fonts, and `ffmpeg`
  remain optional where appropriate.
- **Reproducibility:** source, lockfile, Actions, and container digest are pinned.
  Arch and Rust are rolling, so their exact versions are recorded in
  `BUILD-INFO.txt`; bit-for-bit identity across future toolchain updates is not
  promised.

QEMU's `bdver2` model is a useful compatibility smoke test, but it is not an
FX-4320 benchmark and does not exercise the RX 470. The conservative codegen
choice should still be benchmarked on the real machine before changing flags;
see [the build notes](docs/BUILD.md#piledriver-codegen-benchmark).

## Development

```bash
make check
```

`make check` validates all pinned inputs and local package-source checksums
without network access. Full compilation runs in the pinned Arch container in
GitHub Actions. See [docs/BUILD.md](docs/BUILD.md) for implementation details,
update instructions, attestation verification, and the hardware benchmark
procedure.
