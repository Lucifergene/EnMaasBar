# EnMaasBar

**Your EnMaaS usage, at a glance.**

EnMaasBar brings your EnMaaS usage, estimated spend, and budget status to the macOS menu bar. Share one setup guide with your team. Each engineer connects their own AIR personal API key and sees their own usage. Use AIR for shared reporting.

## Install EnMaasBar on macOS

EnMaasBar requires macOS 14 or newer on Apple silicon or Intel. The verified package path is Homebrew:

```sh
brew tap Lucifergene/tap
brew install --cask enmaas-menubar
```

The cask installs the existing `EnMaaSMenuBar.app` bundle without changing that technical identifier. Open the newly installed app once after an upgrade so macOS registers its embedded widget extension. A direct-download link will be added only after a published release and its checksums are verified.

If Gatekeeper blocks the current ad-hoc-signed build, use the macOS first-open flow in [docs/release.md](docs/release.md#macos-installation). Managed Macs may prohibit that override; follow your organization's software-installation policy.

## Three setup steps

1. **Approve the AIR origin.** Receive `https://<your-air-origin>` from your AIR service owner through a trusted internal channel, then create an owner-only local config:

   ```sh
   mkdir -p ~/.config/enmaas-menubar
   cp config.example.json ~/.config/enmaas-menubar/config.json
   chmod 600 ~/.config/enmaas-menubar/config.json
   ```

   Edit the local copy and replace the tracked placeholder
   `https://air-reporting.example.internal` with the approved origin. Keep internal hostnames and credentials out of issues, screenshots, and pull requests.

2. **Create your personal AIR reporting key.** Each eligible engineer signs in to AIR, follows the personal API-key instructions in its developer guide, and keeps that key private. EnMaasBar never creates, reveals, rotates, or revokes the key, and it never uses the EnMaaS inference master key.

3. **Connect your key.** Open EnMaasBar's settings, paste the key into the secure field, and choose **Verify and replace**. The app stores it in a dedicated macOS Keychain item, verifies the connection, and begins showing only your personal usage.

## Team rollout checklist

- Supply the official AIR origin through a trusted internal channel and confirm the deployment's distribution policy.
- Confirm each engineer is eligible for an AIR personal API key under that deployment's rules.
- Share the verified Homebrew install commands above and the supported first-open instructions.
- Have every engineer create and connect an independent personal key; do not share keys or usage data.
- Use AIR for team, department, and organization reporting. EnMaasBar is intentionally personal-only.
- When AIR provides a personal budget, EnMaasBar can show spend against it, a threshold alert, and explicit budget availability. It does not invent quotas, reset dates, forecasts, or billed cost.

## Capabilities and data caveats

EnMaasBar shows a menu-bar glance metric, popover, single-page dashboard, and four desktop widgets. It can display personal EnMaaS estimated spend, requests, token totals, model and provider breakdowns, aggregate daily history, month-over-month context, KPIs, freshness, and budget status when AIR supplies those values.

AIR ingests reporting data on an hourly cadence. EnMaasBar refreshes its local view about every five minutes; a local refresh does not force AIR to ingest newer activity. Every metric names its queried period and the source's data-through date. “Refreshed” means when EnMaasBar made its request.

EnMaaS spend is an estimate. OpenAI Enterprise is provider-reported usage charges, Anthropic is reported cost, and neither is an invoice. Combined cross-platform totals are marked “Estimates and provider-reported charges; not billed cost.” Partial, missing, empty, failed, stale, and setup states are distinct and never collapse into zero. Personal history uses aggregate daily rows; no per-model daily history, request log, or browser-session data is invented.

## Linux and the `enmaas` CLI

Ubuntu 24.04 on x86_64 or arm64 is supported for **EnMaaS Companion**, the Linux Qt tray counterpart to EnMaasBar, and the cross-platform **`enmaas` CLI**. Linux package installation and build instructions are in [Integrations/Linux/README.md](Integrations/Linux/README.md).

Provision the Linux CLI credential without placing the key on the command line or in shell history:

```sh
read -rs reporting_key
printf '%s\n' "$reporting_key" | enmaas login
unset reporting_key
printf '\n'
```

The CLI stores the credential at `~/.config/enmaas/credential` with owner-only permissions. `ENMAAS_REPORTING_KEY_FILE` may instead point to an existing owner-only file.

## Privacy

EnMaasBar uses only the personal AIR reporting API and your dedicated reporting key. It does not use browser cookies or an SSO session, never reads the EnMaaS inference master key, and sends no telemetry. Requests go to the configured HTTPS AIR origin, disable cookies and local caches, and reject redirects to a different origin without forwarding authorization.

Usage projections stay on your Mac. Widgets read a local, owner-only summary that contains period, status, and usage figures, but no credential, origin, cookie, authentication header, or raw response. Each user sees only their own data; shared reporting remains in AIR.

## Contributors and license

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

On macOS, confirm the address supplied by your organization before verifying
a key in Settings. The app saves a verified key in Keychain for that origin.

On Linux, enter the key through standard input after checking the confirmation
argument against the official address. See the development guide for hidden
terminal entry, legacy migration, and the macOS `--dev-key <path>` workflow.
[Credential setup](docs/development.md#linux-credential-provisioning)

## Security notes

- Only a dedicated reporting key is used; a master key is never requested.
- No browser cookies, SSO session, or dashboard-session code is enabled in v1.
- Requests use HTTPS, reject redirects, disable cookies, bypass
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
## Contributors and license

Contributions follow the test, commit-signoff, and security requirements in [CONTRIBUTING.md](CONTRIBUTING.md). Security reports are handled privately as described in [SECURITY.md](SECURITY.md).
Licensed under the [Apache License 2.0](LICENSE).
