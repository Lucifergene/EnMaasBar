# Development and native verification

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

Edit only the local copy. `ENMAAS_AIR_ORIGIN` overrides it for a single shell.
When neither value is present, the app intentionally reaches the tracked
placeholder and displays a configuration-required state instead of sending the
reporting key or fabricating usage.

### macOS development key

Use a dedicated reporting key in an owner-only file outside the repository:

```sh
mkdir -p ~/.config/enmaas-menubar
chmod 700 ~/.config/enmaas-menubar
touch ~/.config/enmaas-menubar/reporting-key
chmod 600 ~/.config/enmaas-menubar/reporting-key
```

Put the key in the file with a secure editor, then launch with:

```sh
bash scripts/build-app.sh
open dist/EnMaaSMenuBar.app --args --dev-key ~/.config/enmaas-menubar/reporting-key
```

Production builds use the dedicated Keychain item and never read a master key.

### Linux credential provisioning

```sh
printf '%s\n' 'REPORTING_KEY' | swift run enmaas login
```

The CLI writes `~/.config/enmaas/credential` atomically and requires mode
`0600`. `ENMAAS_REPORTING_KEY_FILE` may point to another owner-only file.

## Standard verification

Run all Swift targets:

```sh
swift test
```

Run the live, read-only AIR probe without printing the key:

```sh
bash scripts/test-live-reporting.sh
```

The script reads `ENMAAS_REPORTING_KEY_FILE` or defaults to
`~/.config/enmaas-menubar/reporting-key`.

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

## Native widget verification — 2026-12-31

This run used the local reporting-key file at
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

Provisioned builds try
`~/Library/Group Containers/group.com.akundu.enmaas-menubar.shared/widget-snapshot.json`
first when macOS resolves the group. Ad-hoc builds go directly to
`~/Library/Containers/com.akundu.enmaas-menubar.widget/Data/Library/Application Support/widget-snapshot.json`,
which is also the fallback for provisioned builds. The widget uses its sandbox
home directory to read that file. macOS can require user authorization for the
app to write into the widget's container. If that location is unavailable, the
app writes to its own Application Support directory, which the widget cannot
read. Set `ENMAAS_WIDGET_SNAPSHOT_DIAGNOSTICS=1` at launch and capture standard
error to see the actual write path.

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

- [ ] Add-widget gallery shows all four EnMaaS widgets under the expected names.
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
Then Control-click the desktop, choose **Edit Widgets**, search for **EnMaaS**,
and add the widget again. Use the PlugInKit command above to verify that the
extension points at the current `/Applications` path.
