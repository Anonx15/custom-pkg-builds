# Standalone pleamar for Arch Linux

This builds [pleamar](https://github.com/k4ditano/pleamar) for one machine:
Arch Linux x86_64, Hyprland, AMD FX-4320, and Radeon RX 470. It does not install
the pleamar window manager, Marea, a background service, or a compiler on the
workstation. The package is tuned for the FX-4320 (`bdver2`); do not install it
on another CPU without checking compatibility.

## Install and start

1. After the changes are merged and the first publish job succeeds, check that the
   [rolling release](https://github.com/Anonx15/custom-pkg-builds/releases/tag/repo)
   has a package and a database. Append this to the end of `/etc/pacman.conf`:

   ```ini
   [custom-pkg-builds]
   SigLevel = Optional TrustedOnly
   Server = https://github.com/Anonx15/custom-pkg-builds/releases/download/repo
   ```

   This setting applies **only** to this repository and permits unsigned
   packages. Leave the signature policy for the official Arch repositories
   unchanged. See below for the signed setup.

2. Install while doing a full system update:

   ```sh
   sudo pacman -Syu pleamar
   ```

   If the Radeon Vulkan driver or a desktop font is missing, install
   `vulkan-radeon` and/or `ttf-dejavu` with pacman. No separate graphics tuning
   or audio service is needed to try the bar.

3. Try the example from a terminal in Hyprland:

   ```sh
   env PLEAMAR_NO_SKILL_REFRESH=1 /usr/bin/pleamar --scene /usr/share/pleamar/examples/bar.plm
   ```

   Stop the test with Ctrl+C. For the bar to start the next time you log in, add this
   to your `~/.config/hypr/hyprland.conf`:

   ```ini
   exec-once = env PLEAMAR_NO_SKILL_REFRESH=1 /usr/bin/pleamar --scene /usr/share/pleamar/examples/bar.plm
   ```

   The environment setting disables pleamar's optional AI editor-skill refresh.
   If you want to edit the bar, copy the entire examples directory into your home
   config directory and point the command at your own copy. Package upgrades won't
   overwrite it. If you previously used the upstream installer, remove its old
   autostart line so that it does not start a second copy.

## Updates and verification

Run `sudo pacman -Syu` as usual; pacman will pick up new pleamar versions from
the rolling release. Restart the bar (or log out and back in) to use an update.
You can remove pleamar with `sudo pacman -R pleamar` and remove the Hyprland line.

The release includes `SHA256SUMS`. It checks downloads for corruption, but it is
not a signature. To independently check that a downloaded package was built by
this repository's main-branch Actions workflow, use GitHub CLI if available:

```sh
gh attestation verify ./pleamar-*.pkg.tar.zst --repo Anonx15/custom-pkg-builds \
  --signer-workflow Anonx15/custom-pkg-builds/.github/workflows/build.yml \
  --source-ref refs/heads/main
```

For pacman signature verification on every update, configure the GitHub Actions
secret `PACKAGER_GPG_PRIVATE_KEY` with a dedicated ASCII-armored private key that
CI can use without a passphrase. Only use this setup after signed assets appear
in the release. Import the matching public key, verify its fingerprint against a
trusted copy, and locally sign it in pacman's keyring:

```sh
sudo pacman-key --add packager-public.asc
sudo pacman-key --finger PACKAGER_KEY_FINGERPRINT
sudo pacman-key --lsign-key PACKAGER_KEY_FINGERPRINT
```

Replace `PACKAGER_KEY_FINGERPRINT` with the full verified fingerprint, then change
the custom repository's `SigLevel` to `Required TrustedOnly`.

## Maintaining the package

- The weekly release check opens or updates an issue when a newer stable
  upstream version is available. It does not build or publish unreviewed code.
- In `pleamar/PKGBUILD`, update `pkgver`, reset `pkgrel` to 1, and update
  `_commit` to the **commit** behind the reviewed release tag. Download the
  commit tarball referenced by `source`, and update both its SHA-256 and
  BLAKE2 checksums. From `pleamar/`, run
  `makepkg --printsrcinfo > .SRCINFO` as a normal user on Arch. Increase
  `pkgrel` instead for packaging-only changes that should update installed copies.
- The build checks source hashes, compiles with the upstream dependency lock,
  runs upstream Rust tests, and installs the result in a fresh Arch container
  for a headless version and scene check. CI runs the tuned binary under a
  QEMU Piledriver CPU model rather than assuming the runner has the same CPU.
  The build keeps Piledriver tuning but disables four legacy instruction
  extensions that QEMU cannot emulate (TBM, XOP, FMA4, and LWP); normal AVX and
  FMA remain enabled. QEMU is not installed on the workstation.
  Only a push to `main` publishes the package and pacman database.

This repository's build files are [MIT licensed](LICENSE). Pleamar is BSD-3-Clause;
its license and generated dependency license notices ship under
`/usr/share/licenses/pleamar/`.
