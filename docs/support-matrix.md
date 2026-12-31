# Support matrix

| Platform | Architecture | Supported surfaces | Distribution |
| --- | --- | --- | --- |
| macOS 14+ | arm64 | Menu bar, popover, dashboard window, widgets, CLI | Universal ZIP, Homebrew cask and formula |
| macOS 14+ | x86_64 | Menu bar, popover, dashboard window, widgets, CLI | Universal ZIP, Homebrew cask and formula |
| Ubuntu 24.04 | x86_64 | Qt tray companion and CLI | `.deb`, CLI tarball |
| Ubuntu 24.04 | arm64 | Qt tray companion and CLI | `.deb`, CLI tarball |
| Windows | — | Not supported | Not distributed |

## macOS notes

- The app is universal and ad-hoc signed. Developer ID notarization is deferred.
- Gatekeeper first-launch friction is documented in the README.
- Widgets are supported in all four families: My Overview, Model Mix, Daily
  Trend, and Personal Dashboard.
- App Group snapshots are used only when both host app and extension are
  properly provisioned. Ad-hoc builds use the widget container as described in
  [architecture.md](architecture.md).

## Linux notes

- The Qt companion requires Qt 6 Widgets and, on GNOME, the AppIndicator
  extension for a conventional tray icon. The summary window remains available
  without the extension.
- The companion never performs network I/O itself; it invokes the CLI
  asynchronously.
- `.deb` packages declare their Ubuntu 24.04 runtime dependencies and are
  verified in clean containers for install, upgrade, and purge.
- Linux does not include the SwiftUI dashboard, widgets, or Channel 2 support.

## CLI notes

The CLI is supported on macOS and Ubuntu for:

- `enmaas status --json`
- `enmaas status --start <yyyy-MM-dd> --end <yyyy-MM-dd>`
- `enmaas status --platform <name>`
- `enmaas login`

Exit codes are stable: `0` success, `1` fetch or decode failure, and `2`
missing or unsafe credentials.
