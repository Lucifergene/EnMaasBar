# EnMaasBar support matrix

| Product | Surface | Operating systems | Data and install scope |
| --- | --- | --- | --- |
| **EnMaasBar** | macOS menu bar, popover, dashboard window, and widgets | macOS 14+ | Personal AIR data only; verified Homebrew cask path |
| **EnMaaS Companion** | Linux Qt tray and summary window | Ubuntu 24.04 x86_64/arm64 | Personal AIR data only through the CLI; `.deb` and CLI tarball |
| **`enmaas`** | Cross-platform command line | macOS 14+ and Ubuntu 24.04 x86_64/arm64 | Personal AIR data only; Linux archives, macOS install channel pending verified formula |

| Platform | Architecture | Supported surfaces | Distribution |
| --- | --- | --- | --- |
| macOS 14+ | arm64 | Menu bar, popover, dashboard window, widgets, CLI | Universal ZIP pending publication; verified Homebrew cask path |
| macOS 14+ | x86_64 | Menu bar, popover, dashboard window, widgets, CLI | Universal ZIP pending publication; verified Homebrew cask path |
| Ubuntu 24.04 | x86_64 | Qt tray companion and CLI | `.deb`, CLI tarball |
| Ubuntu 24.04 | arm64 | Qt tray companion and CLI | `.deb`, CLI tarball |
| Windows | — | Not supported | Not distributed |

## macOS notes

- EnMaasBar is universal and ad-hoc signed. Developer ID notarization is
  deferred.
- Gatekeeper first-launch friction is documented in the release instructions.
- Widgets are supported in all four families: EnMaasBar · My usage,
  EnMaasBar · Model Mix, EnMaasBar · Daily Trend, and EnMaasBar · Personal
  Dashboard.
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
- EnMaaS Companion does not include the SwiftUI dashboard, macOS widgets, or
  Channel 2 support.

## CLI notes

The CLI is supported on macOS and Ubuntu for:

- `enmaas status --json`
- `enmaas status --start <yyyy-MM-dd> --end <yyyy-MM-dd>`
- `enmaas status --platform <name>`
- `enmaas login --confirm-origin <https-origin> [--migrate-legacy]`

Exit codes are stable: `0` success, `1` fetch or decode failure, and `2`
missing or unsafe credentials.
