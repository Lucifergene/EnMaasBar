# EnMaasBar development and native verification

EnMaasBar is the macOS product. EnMaaS Companion is the Linux Qt counterpart,
and `enmaas` is the cross-platform CLI. Development keeps those product names
while preserving the existing executable, bundle, widget-kind, package, and
config identifiers.

## Local setup

Install Swift 6 and, for the macOS app, the current macOS SDK. Clone the
repository and run the full suite before making changes:

```sh
swift test
```

### Origin configuration

Create an owner-only configuration file with the deployment AIR origin:

```sh
mkdir -p ~/.config/enmaas-menubar
cp config.example.json ~/.config/enmaas-menubar/config.json
chmod 600 ~/.config/enmaas-menubar/config.json
```

Set the local file to the HTTPS origin supplied by your organization. The file
must be regular, owner-only, and under a directory owned by you that other users
cannot write to. `ENMAAS_AIR_ORIGIN` takes precedence as a candidate. You still
have to confirm the address during setup. A missing or invalid origin, or an
origin that differs from the saved binding, blocks authenticated requests.

### macOS development key

To migrate an existing owner-only reporting key file, set
`ENMAAS_REPORTING_KEY_FILE` to its path and pass the approved HTTPS origin
explicitly. Substitute the origin supplied by your organization for the example.

```sh
ENMAAS_REPORTING_KEY_FILE="$HOME/.config/enmaas-menubar/reporting-key" \
  swift run enmaas login --confirm-origin https://air-reporting.example.internal --migrate-legacy
bash scripts/build-app.sh
open dist/EnMaaSMenuBar.app --args --dev-key ~/.config/enmaas-menubar/reporting-key
```

Keep passing the original path. The CLI verifies the key before committing the
owner-only `.bound` record beside that path and then retires the unbound file.
Use the same `ENMAAS_REPORTING_KEY_FILE` override when provisioning a new
development key through stdin. Production macOS launches use origin-scoped
records in the existing Keychain service. Settings can verify an existing
unbound record after you confirm the displayed origin.

### Linux credential provisioning

Use the organization-supplied HTTPS origin in both local configuration and the
confirmation argument. To enter a new key with Bash without echoing it:

```bash
read -rsp 'AIR personal key: ' key
printf '\n'
printf '%s\n' "$key" | swift run enmaas login --confirm-origin https://air-reporting.example.internal
unset key
```

The CLI uses `~/.config/enmaas/credential` as the legacy path and writes
`credential.bound` beside it. `XDG_CONFIG_HOME` changes the default base
directory, and `ENMAAS_REPORTING_KEY_FILE` selects another base path under a
trusted parent. Use `--migrate-legacy` with the confirmation argument to
verify and migrate an existing unbound credential without entering it again.
Failed verification preserves the legacy record. Once migration succeeds, older
clients that require the unbound item need provisioning again.
## Standard verification

Run all Swift targets:

```sh
swift test
```

Run the live, read-only AIR probe without printing the key:

```sh
bash scripts/test-live-reporting.sh
```

The script reads the bound record beside `ENMAAS_REPORTING_KEY_FILE` or
defaults to `~/.config/enmaas-menubar/reporting-key.bound`.

Use `ENMAAS_REAL_TRANSPORT_TESTS=1 swift test --filter RealURLSessionTransportTests`
with `python3` and `openssl` on PATH to check redirects and TLS against
isolated loopback servers.

Build and install the universal macOS app:

```sh
bash scripts/build-app.sh --install-dir /Applications
```

Quit any running instance before replacing the installed bundle. The script
refuses to overwrite an existing app without manual removal.

Run the native UI accessibility smokes:

```sh
swift scripts/ui-smoke.swift --open
swift scripts/ui-smoke.swift --window
swift scripts/ui-smoke.swift --refresh
```

These commands require Accessibility permission for the invoking terminal.
`--open` verifies the popover; `--window` opens the dashboard window from the
popover; `--refresh` verifies that a manual refresh observes loading and then
a completed ready state. The script fails on stale, setup, authentication,
error, or missing states rather than accepting retained values.

Build and test the Linux companion:

```sh
cmake -S Integrations/Linux -B Integrations/Linux/build
cmake --build Integrations/Linux/build
QT_QPA_PLATFORM=offscreen ctest --test-dir Integrations/Linux/build --output-on-failure
```

Build and verify both `.deb` architectures in clean Ubuntu 24.04 containers:

```sh
DEB_VERSION='0.1.0-1' DEB_ARCHES='amd64 arm64' \
  Integrations/Linux/packaging/build-debs.sh
DEB_ARCH=amd64 DEB_VERSION=0.1.0-1 DEB_UPGRADE_VERSION=0.1.0-2 \
  Integrations/Linux/packaging/verify-debs.sh
DEB_ARCH=arm64 DEB_VERSION=0.1.0-1 DEB_UPGRADE_VERSION=0.1.0-2 \
  Integrations/Linux/packaging/verify-debs.sh
```

Verify the Homebrew tap contract:

```sh
bash packaging/homebrew-tap/tests/tap_contract.sh
```

Use synthetic data for every captured screenshot or fixture. Real usage values
and internal hostnames are not committed; a capture is acceptable only when it
is produced from the synthetic mode or from carefully redacted output.

The standard native loop covers:

- production Keychain behavior and explicit owner-only `--dev-key` development
  launches;
- popover, dashboard-window, refresh, and accessibility states through
  `scripts/ui-smoke.swift`;
- widget gallery privacy, setup, no-data, stale, and ready states, plus the
  system-scheduled refresh label;
- notification permission only after threshold alerts are enabled, never during
  launch or ordinary refresh;
- owner-only origin, key-file, and snapshot permissions.

The opt-in Keychain integration test and live AIR smoke require local
credentials and must never print key material. They are development checks, not
part of the deterministic test suite.

## Native widget verification — 2026-12-31

This run used revision `c9282b9d9b03274df7975aa83b42369e90dbf1b2` on macOS
27.3.1 with Swift 6.4.4. It used the local reporting-key file at
`~/.config/enmaas-menubar/reporting-key`. The key was never printed.

### Build and install

```sh
bash scripts/build-app.sh --install-dir /Applications
```

Observed result:

```text
Build complete!
/Applications/EnMaaSMenuBar.app/Contents/Info.plist: OK
/Applications/EnMaaSMenuBar.app/Contents/PlugIns/EnMaaSWidget.appex/Contents/Info.plist: OK
Installed /Applications/EnMaaSMenuBar.app
```

The script builds the app and extension, signs the extension first and the app
second, verifies both bundles, and installs the resulting app to the requested
directory.

### Code signing and Gatekeeper

```sh
codesign --verify --deep --strict --verbose=2 /Applications/EnMaaSMenuBar.app
```

Observed result:

```text
--prepared:/Applications/EnMaaSMenuBar.app/Contents/PlugIns/EnMaaSWidget.appex
--validated:/Applications/EnMaaSMenuBar.app/Contents/PlugIns/EnMaaSWidget.appex
/Applications/EnMaaSMenuBar.app: valid on disk
/Applications/EnMaaSMenuBar.app: satisfies its Designated Requirement
```

```sh
spctl -a -vv /Applications/EnMaaSMenuBar.app
```

Observed result:

```text
/Applications/EnMaaSMenuBar.app: rejected
```

Exit status was `3`. This is expected for the current ad-hoc signing strategy;
release notes must record this result and document the Gatekeeper workaround.

### PlugInKit registration

```sh
pluginkit -m -p com.apple.widgetkit-extension -i com.akundu.enmaas-menubar.widget -vv
```

Observed result:

```text
+    com.akundu.enmaas-menubar.widget(0.1.0)
            Path = /Applications/EnMaaSMenuBar.app/Contents/PlugIns/EnMaaSWidget.appex
            UUID = <registered-extension-uuid>
       Timestamp = <registration-time>
             SDK = com.apple.widgetkit-extension
       Parent Bundle = /Applications/EnMaaSMenuBar.app
      Display Name = EnMaaSWidget
       Short Name = EnMaaSWidget
      Parent Name = EnMaaSMenuBar
           Platform = macOS

 (1 plug-in)
```

If registration is missing after an install or upgrade, use:

```sh
pluginkit -a /Applications/EnMaaSMenuBar.app/Contents/PlugIns/EnMaaSWidget.appex
pluginkit -e use -p com.apple.widgetkit-extension -i com.akundu.enmaas-menubar.widget
```

### Shared snapshot

On macOS 15 and later, the App Group must be authorized. For developer-signed
builds, set `CODESIGN_IDENTITY`, `APP_PROVISIONING_PROFILE`, and
`WIDGET_PROVISIONING_PROFILE`. Use absolute paths to the profiles for each
bundle, both granting `group.com.akundu.enmaas-menubar.shared`. The build embeds
each profile before signing. An ad-hoc signature can carry the entitlement, but
macOS can deny access to the protected group container. See
[Apple’s App Group documentation](https://developer.apple.com/documentation/xcode/accessing-app-group-containers).

Launch the installed app with:

```sh
open -a /Applications/EnMaaSMenuBar.app --args --dev-key ~/.config/enmaas-menubar/reporting-key
```

Use an isolated normal app session to test production widget publication.
`--dev-key` and `--synthetic` launches intentionally leave placed widgets and
their production files alone. Gallery previews use a usage-free entry.

After removal or an account change, the app revokes local publications and asks
WidgetKit to reload. If Settings reports **Could not clear local widget data**,
use **Retry widget cleanup** after restoring local access. Remove the placed
widget if it still displays previous usage. WidgetKit controls when an already
rendered entry is replaced.

Provisioned builds try
`~/Library/Group Containers/group.com.akundu.enmaas-menubar.shared/widget-snapshot.json`
first when macOS resolves the group. Ad-hoc builds go directly to
`~/Library/Containers/com.akundu.enmaas-menubar.widget/Data/Library/Application Support/widget-snapshot.json`,
which is also the fallback for provisioned builds. The widget uses its sandbox
home directory to read that file. macOS can require user authorization for the
app to write into the widget's container. If that location is unavailable, the
app writes to its own Application Support directory, which the widget cannot
read. Set `ENMAAS_WIDGET_SNAPSHOT_DIAGNOSTICS=1` at launch to emit a write
result code to standard error.

Snapshot observed before the App Group change:

```text
snapshot_path=<owner-only snapshot path> mode=600 size=<positive-size>
dataThrough=<source-complete-date>
refreshedAt=<refresh-time>
state=partial
```

The file persisted after quitting the app and remained mode `0600`.

### App accessibility smoke

```sh
swift scripts/ui-smoke.swift --open
swift scripts/ui-smoke.swift --refresh
```

Observed results:

```text
ui_smoke=verified open panel=true ready=1 required=EST. SPEND errors= windows=1 heights=540
ui_smoke=verified refresh panel=true ready=1 required=EST. SPEND errors= windows=1 heights=540
```

## Pending user-visible verification

- [ ] Add-widget gallery shows all four EnMaasBar widgets under the expected
      names.
- [ ] Each widget renders correctly on the desktop at its approved size.
- [ ] Widgets remain readable in macOS tinted, vibrant, and monochrome modes.
- [ ] VoiceOver reads the expected state, values, period, data-through, and
      last-update summaries.
- [ ] A placed widget continues to display its last snapshot while the app is
      not running, and refreshes after the app relaunches.

## Homebrew install and upgrade caveat

Homebrew cask upgrades can move or replace the `.app` while WidgetKit and
PlugInKit still remember the previous bundle path. After an upgrade, open the
new app once so Launch Services and PlugInKit re-register the embedded
extension. If a placed widget still shows an old build after the app writes a
fresh snapshot to a shared location, Control-click the widget and choose **Remove Widget**.
Then Control-click the desktop, choose **Edit Widgets**, search for
**EnMaasBar**, and add the widget again. Use the PlugInKit command above to
verify that the
extension points at the current `/Applications` path.
