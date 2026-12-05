# Security policy

This is a personal package repository for standalone `pleamar`, not a general
support service. Only the latest delivered build on `main` is supported.

## Reporting a problem

Please use GitHub's private vulnerability reporting for this repository when a
problem affects the build, package, or delivery process. Do not include tokens,
workstation paths, scene contents, or personal configuration in a public issue.

For an upstream pleamar vulnerability, report it to
`k4ditano/pleamar` as well; this repository does not maintain upstream code.

## Verifying a package

Download only the final `pleamar-<version>-x86_64` artifact from a successful
run of `.github/workflows/build.yml` on `main`. Check `SHA256SUMS` and verify the
Sigstore provenance with:

```bash
gh attestation verify pleamar-0.8.8-1-x86_64.pkg.tar.zst \
  --repo Anonx15/custom-pkg-builds \
  --signer-workflow Anonx15/custom-pkg-builds/.github/workflows/build.yml
```

See [docs/BUILD.md](docs/BUILD.md) for offline verification and the limits of the
attestation.

## Build isolation

- Source archive, lockfile, Actions, and the Arch container are pinned.
- Build jobs have only `contents: read`; they receive no secrets.
- Compilation runs as an unprivileged user inside an ephemeral container.
- Only the final same-repository attestation job receives `id-token: write` and
  `attestations: write`.
- Fork and Dependabot pull requests skip attestation because they do not receive
  the required OIDC permission.

The rolling Rust and Arch package sets are recorded in `BUILD-INFO.txt` but are
not independently pinned. An attestation identifies the workflow and inputs; it
is not a guarantee that software is vulnerability-free.
