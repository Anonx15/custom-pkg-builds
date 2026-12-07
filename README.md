# Pleamar for the FX-4320

One Arch Linux package for an AMD FX-4320, Radeon RX 470 and Hyprland. The
binary requires the FX instruction set; it is not a generic x86-64 download.
It includes Luau and mimalloc, but not Pleamar's screen-reader integration.

## Set up publishing once (repository owner)

1. In **Settings → Pages**, set **Source** to **GitHub Actions**. In
   **Settings → General → Releases**, enable release immutability before
   publishing the first version. In **Settings → Actions → General**, enable
   **Allow GitHub Actions to create and approve pull requests**. Require the
   `verify` check on `main` once GitHub offers it.
2. On your own machine, generate a dedicated signing key and store a backup
   offline. Run this from a trusted terminal with GnuPG and the authenticated
   GitHub CLI. Replace `OWNER/custom-pkg-builds` with your repository:

   ```bash
   signing_home=$(mktemp -d)
   chmod 700 "$signing_home"
   gpg --homedir "$signing_home" --batch --pinentry-mode loopback --passphrase '' \
     --quick-generate-key 'Pleamar Package Repository' ed25519 sign 0
   fingerprint=$(gpg --homedir "$signing_home" --batch --with-colons --fingerprint |
     awk -F: '$1 == "fpr" && !seen++ { print $10 }')
   printf 'Save this full public fingerprint: %s\n' "$fingerprint"
   gpg --homedir "$signing_home" --armor --export-secret-keys "$fingerprint" |
     gh secret set PACMAN_GPG_KEY --repo OWNER/custom-pkg-builds
   ```

   The signing key has no passphrase so Actions can sign unattended; protect
   the GitHub account and the offline backup. Never commit the private key.
   After backing it up, remove the temporary key directory. Keep the full
   fingerprint somewhere trusted outside GitHub to check on the workstation.
3. The next push to `main` runs verification and publishes using the key. If
   the main run already finished without a key, re-run that run. Wait for the
   `publish` job to finish. Without the key, verification still runs but nothing
   is signed or published.

## Install once (workstation)

Replace `OWNER` with the GitHub account name in both places below. Use the
fingerprint saved during key generation, not one copied from the page serving
the download. This block checks the full fingerprint **before** trusting the key:

```bash
(
  set -e
  owner=OWNER
  fingerprint=PASTE_THE_SAVED_FULL_FINGERPRINT
  key=$(mktemp)
  trap 'rm -f "$key"' EXIT
  curl --fail --location --output "$key" \
    "https://${owner,,}.github.io/custom-pkg-builds/pleamar-repo.asc"
  actual=$(gpg --batch --with-colons --show-keys "$key" |
    awk -F: '$1 == "pub" { pubs++ } $1 == "fpr" && !seen++ { fpr=$10 } END { if (pubs == 1) print fpr }')
  if [[ "$actual" != "$fingerprint" ]]; then
    echo 'Signing fingerprint mismatch; not importing the key.' >&2
    exit 1
  fi
  sudo pacman-key --add "$key"
  sudo pacman-key --lsign-key "$fingerprint"
)
```

Append to `/etc/pacman.conf`, using the lowercase account name in the URL:

```ini
[pleamar]
SigLevel = Required DatabaseRequired
Server = https://OWNER.github.io/custom-pkg-builds/$arch
```

```sh
sudo pacman -Syu pleamar vulkan-radeon
```

To launch the packaged example at login, add this to your Hyprland config:

```ini
exec-once = pleamar --scene /usr/share/pleamar/examples/bar.plm
```

To customize the bar, copy the whole examples directory so that the adjacent
Luau script and `common/palette.plm` stay with it. Optional: `pleamar --install-skill`
installs Pleamar guidance for supported coding assistants. It is not needed
to run the bar. See `pacman -Si pleamar` for optional runtime tools.

## Update and roll back

- **Update:** `sudo pacman -Syu`. Approve workflows on an automated upstream
  PR, wait for `verify`, then review and merge it; there is no GitHub App or
  auto-merge. A successful main build updates the signed repository.
- **Roll back:** Download the previous package and its matching `.sig` from
  [Releases](../../releases), or use the cached copies if you have both. In their
  directory, substitute the actual filename and require verification before
  installing (local `pacman -U` need not require signatures by default):

  ```sh
  pkg=pleamar-VERSION-REL-x86_64.pkg.tar.zst
  sudo pacman-key --verify "$pkg.sig" "$pkg" && sudo pacman -U "./$pkg"
  ```

  Under `[options]` in `/etc/pacman.conf`, add `IgnorePkg = pleamar` until
  a fix is published, then remove it. Every version stays in Releases; Pages
  carries only the latest ten. An older binary may stop working after unrelated
  Arch library upgrades. If Pages briefly serves mismatched DB and signature
  generations, retry later; do not relax signature checking.

## Build locally

On an up-to-date Arch system, install `base-devel` and `git`, clone this repo,
and run `makepkg -s` as a normal user. It fetches the locked Cargo dependencies,
then builds and tests offline. Only the release binary targets the FX; the
native tests use generic x86-64. CI records the toolchain and builds against a
pinned Arch image and repository snapshot. Advance the snapshot in
`.github/workflows/build.yml` when a newer compiler or system library is needed.
For packaging changes that alter a published package, bump `pkgrel` so the
workflow can publish a new immutable release. To inspect provenance of a
download, run `gh attestation verify FILE --repo OWNER/custom-pkg-builds`.
