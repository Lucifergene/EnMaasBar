# EnMaaS Companion

This directory contains **EnMaaS Companion**, a standalone Qt 6 Widgets
companion for Linux. It is the Linux counterpart to the macOS product
**EnMaasBar**; it is not the SwiftUI dashboard or widget application. It does
not require Swift to build and never talks to the network itself: every data
request is delegated asynchronously to the `enmaas` CLI with `QProcess`.

## Features

- A system tray icon showing ready, stale, and error glance states.
- A tooltip with the current month-to-date spend and data-through date.
- A refresh action in the tray menu and summary window.
- A summary window with period, MTD spend, requests, tokens, refreshed-at time,
  and per-platform rows for EnMaaS, Cursor, OpenAI, ChatGPT Enterprise,
  OpenAI Cyber, and Anthropic.
- Explicit cost-basis caveat: estimates and provider-reported charges are not
  billed cost.
- Missing or null spend is shown as `no data`, never as zero.
- Exit code `2` from the CLI is shown as a credentials-setup state that points
  to CLI credential setup; exit code `1` and malformed JSON enter an error state and
  the next poll is still scheduled.
- Only one CLI process is active at a time. A refresh cycle runs the MTD
  EnMaaS query and the five platform queries serially.

## Runtime configuration

- **CLI path:** set `ENMAAS_CLI` to an absolute executable path, or leave it
  unset so the companion looks for `enmaas` on `PATH`.
- **Poll interval:** defaults to 300 seconds. Override it with
  `ENMAAS_POLL_INTERVAL_SECONDS` or the `--poll-interval <seconds>` option.
- **Headless/debug run:** `enmaas-companion --once` performs one refresh, logs
  the resulting state, and exits. Exit `0` means ready or stale, `1` means an
  error, and `2` means credentials setup.

Before first use, configure the AIR origin supplied by your organization and
provision the personal key without echoing it:

```sh
read -rs reporting_key
printf '%s\n' "$reporting_key" | enmaas login --confirm-origin <https-origin>
unset reporting_key
printf '\n'
```

The CLI reads the credential from standard input, the temporary shell variable
is cleared, and the companion never stores or displays the credential. Use
`--migrate-legacy` with the same confirmation argument to verify and migrate an
existing unbound credential.
[Credential setup](../../docs/development.md#linux-credential-provisioning)

## Build prerequisites

On Ubuntu 24.04:

```sh
sudo apt-get install \
  build-essential \
  cmake \
  libxkbcommon-dev \
  qt6-base-dev \
  qt6-base-dev-tools
```

Other Linux distributions need a C++17 compiler, CMake 3.21 or newer, Qt 6
Widgets, and the Qt 6 developer tools that provide `moc` and `rcc`.

## Build and test

From the repository root:

```sh
cmake -S Integrations/Linux -B Integrations/Linux/build
cmake --build Integrations/Linux/build
QT_QPA_PLATFORM=offscreen ctest --test-dir Integrations/Linux/build --output-on-failure
```

The test suite includes parser unit tests, asynchronous poller tests, and a
headless `--once` functional smoke against a synthetic `enmaas` stub.

A reproducible builder image is also provided:

```sh
podman build -t enmaas-linux-companion-builder:24.04 Integrations/Linux
podman run --rm -v "$PWD":/work -w /work \
  enmaas-linux-companion-builder:24.04 \
  bash -lc 'cmake -S Integrations/Linux -B /tmp/build && cmake --build /tmp/build && QT_QPA_PLATFORM=offscreen ctest --test-dir /tmp/build --output-on-failure'
```

## Install

```sh
cmake --install Integrations/Linux/build --prefix ~/.local
```

This installs:

- `~/.local/bin/enmaas-companion`
- `~/.local/share/applications/io.enmaas.EnMaaSCompanion.desktop`
- SVG and 16×16 PNG icons under `~/.local/share/icons/hicolor`

Run `update-desktop-database ~/.local/share/applications` if your desktop does
not discover the launcher immediately.

## Tray support and fallback

KDE Plasma (Wayland and X11) and most X11 desktop environments support
`QSystemTrayIcon` directly.

GNOME does not expose conventional tray icons by default. Install the GNOME
AppIndicator and KStatusNotifier extension, commonly packaged as
`gnome-shell-extension-appindicator`, then log out and back in (Wayland) or
restart the GNOME Shell session (X11).

When no tray is available, the companion automatically opens the summary window
instead. The installed `.desktop` launcher also opens that window, so the
application remains usable without a tray extension.

## Manual desktop smoke checklist

These checks require a real Linux desktop session and have not been certified
by the headless test suite.

1. **KDE Wayland:** launch EnMaaS Companion, confirm the tray icon appears,
   hover to check the MTD spend/data-through tooltip, open the summary from the
   tray, and use Refresh.
2. **X11:** repeat the KDE checks under an X11 session.
3. **GNOME with AppIndicator:** install and enable the extension, restart the
   session, and repeat the tray checks.
4. **GNOME without a tray:** launch from the applications menu, confirm the
   summary window opens directly, and use its Refresh action.
5. After quitting each session, confirm no `enmaas status` process remains.

Do not treat the headless `QT_QPA_PLATFORM=offscreen` smoke as proof that these
interactive tray behaviors passed.
