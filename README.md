# custom-pkg-builds

Arch Linux (`x86_64`) package build, verification, and rolling repository pipeline for standalone **`pleamar`** (`k4ditano/pleamar`) running on **Hyprland**, tuned strictly for a single workstation:

- **CPU:** AMD FX-4320 (Piledriver / Family 15h Model 2 / `bdver2`)
- **GPU:** HIS Radeon RX 470 IceQ X² OC 4GB (Polaris 10 / GFX8, Mesa RADV + RadeonSI)
- **Compositor:** Hyprland (layer-shell, native Hyprland Unix socket IPC, `ext-session-lock`)

---

## Architecture & Key Design Decisions

1. **Host-vs-Target Toolchain Isolation (`config/target-flags.env`)**:
   - Cargo builds with `--target x86_64-unknown-linux-gnu` and `CARGO_TARGET_X86_64_UNKNOWN_LINUX_GNU_RUSTFLAGS` so `build.rs` and proc-macros remain runnable on GitHub Actions Intel/AMD runners while `pleamar` and its C/C++ crates (`luau0-src`, `libmimalloc-sys`) compile strictly for `bdver2`.
   - Both Rust (`-C target-cpu=bdver2 -C target-feature=-avx`) and GCC (`-march=bdver2 -mtune=bdver2 -mprefer-vector-width=128`) emit zero `%ymm` instructions, avoiding pre-LLVM-24.1 256-bit Piledriver stalls while keeping 128-bit VEX XMM + FMA3/FMA4 in C/C++ (`luau0-src`) and passing `verify-isa.sh`.
   - `-C opt-level=2` and `-O2` bound instruction cache pressure on FX-4320's shared 64 KiB 2-way L1i; `-fcf-protection` is omitted because FX-4320 lacks Intel CET (`endbr64` wastes L1i bytes); Rust `thin` LTO (`codegen-units=1`) optimizes across crates cleanly without doubling Fat-LTO link memory.

2. **Three-Way Hardening + Frame-Pacing Balance**:
   - `panic = "unwind"` preserved (`pleamar` uses `catch_unwind` recovery in `lib.rs`/`gpu.rs` and `mlua`/`luau0-src` C++ FFI boundaries).
   - Standard `mimalloc` (avoiding `secure` guard-page overhead on desktop animations while preventing glibc reload memory retention).
   - Low-cost ELF/C++ hardening retained: `ET_DYN` PIE, `GNU_RELRO` + `BIND_NOW`, non-exec `GNU_STACK`, `DT_RELR`, `-fstack-clash-protection`, `-fstack-protector-strong`, `_FORTIFY_SOURCE=3`, `_GLIBCXX_ASSERTIONS`, and `cargo-auditable` `.dep-v0` SBOM embedding.
   - Runtime-overhead flags (`-C overflow-checks=yes`, `-C force-frame-pointers=yes`, `-fno-omit-frame-pointer`) omitted.

3. **Standalone Hyprland Trimming & Minimal Dependencies**:
   - Built with `--no-default-features --features luau,mimalloc` (drops `accesskit` / `accesskit_unix` / AT-SPI client crates; `src/a11y.rs` compiles cleanly to zero-sized no-op stubs).
   - Drops compositor-only and unneeded dependencies (`clang`, `llvm`, `seatd`, `libinput`, `pipewire`, `openssl`, `opus`, `xorg-xwayland`, `sqlite`).
   - `depends` is restricted strictly to linked/required Wayland, XKB, PAM, fontconfig, and Polaris 10 Vulkan/Mesa libraries.

4. **Loud Verification Gates**:
   - `scripts/audit-deps.sh`: Fails on actual RustSec CVEs in `Cargo.lock` (without aborting on `unmaintained` warnings).
   - `scripts/verify-isa.sh`: Disassembles unstripped `.symtab` binaries and fails on post-`bdver2` instructions or unguarded `%ymm` registers outside runtime CPUID-dispatched kernels.
   - `scripts/verify-pkg.sh`: Extracts built `.pkg.tar.zst` archives and fails on missing hardening flags, unresolved `ldd` linkage, leaked build RPATHs, missing `.dep-v0` SBOM, `cargo audit bin` vulnerabilities, or `qemu-x86_64 -cpu Opteron_G5` execution failures.

---

## Hyprland Integration

`pleamar` connects natively to Hyprland's IPC sockets (`$XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE/.socket.sock`), anchors bars/panels via `wlr-layer-shell`, locks screens via `ext-session-lock` + PAM (`/etc/pam.d/pleamar` if present, otherwise `/etc/pam.d/login`), and manages `~/.config/pleamar/`.

1. Create your scene directory and autostart file:

```bash
mkdir -p ~/.config/pleamar/shells
cp /usr/share/pleamar/examples/bar.plm ~/.config/pleamar/shells/bar.plm
cp /usr/share/pleamar/examples/bar.luau ~/.config/pleamar/shells/bar.luau

cat > ~/.config/pleamar/autostart <<'EOF'
pleamar --scene ~/.config/pleamar/shells/bar.plm
EOF
```

2. Add to `~/.config/hypr/hyprland.conf`:

```ini
exec-once = pleamar --autostart
```

---

## Local Build & Rolling Pacman Repository (`repo-x86_64`)

### Local Clean-Room Build

```bash
./scripts/build-all.sh
sudo pacman -U out/pleamar-*.pkg.tar.zst
```

### Installing From the Rolling Pacman Repository (`repo-x86_64`)

#### Option A: Simple Personal Setup (Scoped strictly to `[custom-fx4320]`)

Add the following to `/etc/pacman.conf` (keeping global `SigLevel` untouched for Arch's official repos):

```ini
[custom-fx4320]
SigLevel = Optional TrustAll
Server = https://github.com/Anonx15/custom-pkg-builds/releases/download/repo-x86_64
```

Then install and update normally:

```bash
sudo pacman -Syu pleamar
```

#### Option B: Signed Pacman Repository (GPG)

1. Configure repository secrets in GitHub:
   - `PACMAN_GPG_KEY`: ASCII-armored private signing key
   - `PACMAN_GPG_KEY_ID`: Key fingerprint/ID
2. Trust your signing key on the FX-4320 workstation (`sudo pacman-key --add pubkey.asc && sudo pacman-key --lsign-key <KEY_ID>`) and configure `/etc/pacman.conf`:

```ini
[custom-fx4320]
SigLevel = Required DatabaseRequired
Server = https://github.com/Anonx15/custom-pkg-builds/releases/download/repo-x86_64
```

Then install and update normally:

```bash
sudo pacman -Syu pleamar
```
