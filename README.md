# Personal AI Usage Monitor

Personal AI Usage Monitor is a native, personal-only companion for an AIR
reporting service. It shows EnMaaS and cross-platform AI usage in a macOS menu
bar, popover, dashboard window, and desktop widgets, and provides a Linux Qt
tray companion plus a cross-platform `enmaas` CLI. It reads only a dedicated
reporting key and never accesses a master API key or browser session.

The application is privacy-first: every displayed number is tied to a queried
period and a data-through date, estimated and provider-reported cost bases are
distinct, and partial, failed, empty, stale, and setup states never appear as
zero or fresh data.

## Screenshots

No screenshots are committed yet. Real screenshots may contain personal usage
values, so they will be added only after capture with synthetic data or after
careful redaction. The UI smoke scripts in [docs/development.md](docs/development.md)
are the current automated visual and accessibility check.

## Prerequisites

- macOS 14 or newer on Apple silicon or Intel for the app, widgets, and CLI.
- Ubuntu 24.04 on x86_64 or arm64 for the Qt companion and CLI.
- Swift 6 for building from source. The macOS app also requires the macOS SDK.
- No third-party Swift dependencies are used.

## Install

### macOS with Homebrew

After the project chooses a public repository and tap, replace the placeholders
and install:

```sh
brew tap OWNER/homebrew-tap https://github.com/OWNER/homebrew-tap
brew install --cask enmaas-menubar
brew install enmaas
```

The `.app` is ad-hoc signed because Developer ID notarization is deferred.
If Gatekeeper blocks the first launch, right-click
`EnMaaSMenuBar.app` and choose **Open**, or remove quarantine for this app:

```sh
xattr -d com.apple.quarantine /Applications/EnMaaSMenuBar.app
```

Open the newly installed app once after a cask upgrade so Launch Services and
PlugInKit register the embedded widget. If a placed widget still shows an old
build, remove and re-add it.

### Linux with `.deb`

Download the Ubuntu 24.04 package matching the CPU architecture, verify it
against `SHA256SUMS`, and install:

```sh
sudo apt install ./enmaas-companion-vX.Y.Z-linux-amd64.deb
```

Use `...-linux-arm64.deb` on arm64.

### Build from source

```sh
swift build
swift test
bash scripts/build-app.sh
```

Linux companion instructions and container-based package verification are in
[Integrations/Linux/README.md](Integrations/Linux/README.md) and
[docs/development.md](docs/development.md).

## Configuration

### AIR origin

The AIR origin is deployment configuration. Tracked examples use only
`https://air-reporting.example.internal`; the application resolves a real origin
in this order:

1. `ENMAAS_AIR_ORIGIN` in the environment.
2. `airOrigin` in the owner-only file
   `~/.config/enmaas-menubar/config.json`.
3. The tracked placeholder
   `https://air-reporting.example.internal`, which renders a distinct
   configuration-required state and makes no network request.

Copy [config.example.json](config.example.json) to
`~/.config/enmaas-menubar/config.json`, replace the placeholder with the
deployment origin, and set owner-only permissions:

```sh
mkdir -p ~/.config/enmaas-menubar
cp config.example.json ~/.config/enmaas-menubar/config.json
chmod 600 ~/.config/enmaas-menubar/config.json
```

The environment override is useful for temporary or test deployments. Invalid
HTTPS values and non-owner-only config files are rejected rather than silently
falling back.

### Reporting key

On macOS, production credentials use a dedicated Keychain item. For local
development, pass an owner-only key file outside the repository:

```sh
open dist/EnMaaSMenuBar.app --args --dev-key ~/.config/enmaas-menubar/reporting-key
```

On Linux, provision the dedicated reporting key through standard input:

```sh
printf '%s\n' 'REPORTING_KEY' | enmaas login
```

The credential is stored at `~/.config/enmaas/credential` with owner-only
permissions. `ENMAAS_REPORTING_KEY_FILE` may point to an existing owner-only
file. Do not put the key in a screenshot, bug report, shell history, or
environment file committed to the repository.

## Security notes

- Only a dedicated reporting key is used; a master key is never requested.
- No browser cookies, SSO session, or dashboard-session code is enabled in v1.
- Requests use HTTPS, reject cross-origin redirects, disable cookies, bypass
  local caches, and never log credentials or response bodies.
- Linux credential files with group or world permissions are rejected.
- Widget snapshots contain usage summaries only, not credentials.
- See [SECURITY.md](SECURITY.md) for vulnerability reporting guidance.

## Support matrix

The complete operating-system, architecture, packaging, and feature matrix is
in [docs/support-matrix.md](docs/support-matrix.md). Windows is not supported.

## Documentation

- [Architecture](docs/architecture.md)
- [Data sources and labeling rules](docs/data-sources.md)
- [Development and native verification](docs/development.md)
- [Release process](docs/release.md)
- [Publication options and history audit](docs/publication.md)

## License

Licensed under the [Apache License 2.0](LICENSE).
