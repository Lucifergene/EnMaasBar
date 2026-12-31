# Homebrew tap reference

This directory is the reference copy of a future Homebrew tap repository. The
main repository has no GitHub remote yet, so the Ruby files intentionally use
the constant `GITHUB_REPO = "Lucifergene/EnMaasBar".freeze` (already filled). The bump script fills
that constant and the placeholder SHA-256 digests when a stable release is
published. `:no_check` is deliberately not used.

## Release assets

The tap consumes these stable release artifacts:

- `EnMaaSMenuBar-vX.Y.Z-macos-universal.zip`
- `enmaas-companion-vX.Y.Z-linux-amd64.deb`
- `enmaas-companion-vX.Y.Z-linux-arm64.deb`
- `enmaas-vX.Y.Z-macos-arm64.tar.gz`
- `enmaas-vX.Y.Z-macos-x86_64.tar.gz`
- `enmaas-vX.Y.Z-linux-x86_64.tar.gz`
- `enmaas-vX.Y.Z-linux-arm64.tar.gz`
- `SHA256SUMS`

The cask uses the universal macOS ZIP. The formula uses the four CLI tarballs.

## Bump flow

After a stable GitHub release is published:

```sh
scripts/tap-bump.sh --tag vX.Y.Z --repo OWNER/REPO
```

The script verifies that the release is neither a draft nor a prerelease,
downloads all release assets, validates them against `SHA256SUMS`, updates the
version, repository placeholder, and checksums in the cask and formula, runs
`brew audit --strict --online`, and prints a unified diff for the bump PR.
Add `--open-diff` to open the generated patch. The script is idempotent and
fails on a prerelease, a missing artifact, or a checksum mismatch.

For offline simulation, the contract test uses `--manifest-dir` with a local
fixture and `--tap-dir` with a copied tap. `--skip-audit` is only for that
local fixture test; the normal release path still runs the Homebrew audit.

## Local verification on 2026-12-31

```sh
ruby -c packaging/homebrew-tap/Casks/enmaas-menubar.rb
ruby -c packaging/homebrew-tap/Formula/enmaas.rb
```

Both commands printed `Syntax OK`.

```sh
brew style packaging/homebrew-tap/Casks/enmaas-menubar.rb packaging/homebrew-tap/Formula/enmaas.rb
```

Result: `2 files inspected, no offenses detected`.

The current Homebrew build cannot audit local file paths:

```text
Error: Calling `brew audit [path ...]` is disabled. Use `brew audit [name ...]` instead.
```

Therefore `brew style` was the local fallback. A published tap must still pass
the script’s normal `brew audit --strict --online` step before the bump PR.

```sh
bash packaging/homebrew-tap/tests/tap_contract.sh
```

Result: `Homebrew tap contract passed`. The test validated both Ruby files,
the bump script’s syntax, the placeholder convention, a successful fixture
update, idempotency, prerelease rejection, missing-artifact rejection, and
checksum-mismatch rejection.

```sh
swift test
```

Result: exit `0`, with passing test runs of 9, 67, 89, and 10 tests, for 175
tests total. One synthetic local Keychain check was reported skipped by the
Swift Testing runner, matching the environment-dependent behavior on this host.
