# Architecture

Personal AI Usage Monitor is split into a portable Swift core and thin platform
layers. The core owns configuration, credentials, network requests, decoding,
aggregation, and state transitions. The macOS app and widgets render those
states. The Linux companion delegates all network access to the CLI.

## Targets

- **EnMaaSCore** — portable Swift 6 core. It has no SwiftUI, Combine, or
  third-party dependency. It contains the origin resolver, AIR client and
  endpoint extensions, decoders, `UsageEngine`, credential stores, formatting,
  and widget snapshot models.
- **EnMaaSMenuBar** — macOS SwiftUI `MenuBarExtra`, popover, single-page
  dashboard window, settings, and threshold notifications.
- **EnMaaSWidgetKit** — shared widget display models and formatting.
- **EnMaaSWidget** — WidgetKit extension rendering four widget families.
- **EnMaaSCLI** — cross-platform `enmaas status` and `enmaas login` commands.
- **Integrations/Linux** — Qt 6 Widgets companion. It launches the CLI with
  `QProcess`, has no shell interpolation, and allows only one poll in flight.

## AIR origin resolution

`AIROriginResolver` is shared by the macOS app and CLI:

1. `ENMAAS_AIR_ORIGIN`
2. `airOrigin` from `~/.config/enmaas-menubar/config.json`
3. `https://air-reporting.example.internal`

The configuration file must be a regular file with no group or world
permission bits. The placeholder is treated as a configuration-required state:
`AIRClient` refuses to construct a request, sends no credential, and publishes
an explicit error rather than fabricating a zero-value response.

## Refresh and snapshot flow

```text
Credential store
        │
        ▼
UsageEngine ──── AIRClient ──── AIR reporting API
        │
        ├─ UsageSnapshot        selected EnMaaS deep-dive
        ├─ PersonalOverview     month-to-date aggregate + insights
        └─ WidgetSnapshot       credential-free persisted summary
```

`UsageEngine` is an actor. It coalesces overlapping refreshes, refreshes on
launch and demand, wakes when due, retains a stale snapshot on failure, and
invalidates in-flight work when credentials are replaced or removed. A
401 stops automatic retries and enters the sign-in-required state. A 403 is
reported as access denied. 429 and 503 responses retry at most three times and
clamp `Retry-After` to 300 seconds.

The selected dashboard range and the month-to-date overview are deliberately
separate. Changing a deep-dive range does not change the overview used for the
menu-bar default metric, widgets, and all-platform month-to-date total.

## Personal overview

`PersonalOverview` combines:

- EnMaaS month-to-date snapshot
- Cursor, OpenAI, ChatGPT Enterprise, OpenAI Cyber, and Anthropic snapshots
- Daily trend, month-over-month, KPIs, freshness, budget, and catalog

Only platform snapshots whose period matches the month-to-date window can
contribute to the combined total. Missing periods, partial coverage, disabled
platforms, and failed platforms are explicitly disclosed. The all-platform
total uses a `~` marker when partial and always states that estimates and
provider-reported charges are not billed cost.

## Widget snapshot resolution

`WidgetSnapshotStore` writes a credential-free JSON snapshot and reloads
WidgetKit timelines after a successful write. The store resolves paths in this
order:

1. The App Group container when both the app and widget are properly signed and
   provisioned for `group.com.akundu.enmaas-menubar.shared`.
2. The widget container at
   `~/Library/Containers/com.akundu.enmaas-menubar.widget/Data/Library/Application Support/widget-snapshot.json`
   for ad-hoc builds.
3. The host app’s Application Support directory only as a final fallback when a
   protected location is unavailable. The widget cannot read this fallback, so
   a diagnostic path is available with `ENMAAS_WIDGET_SNAPSHOT_DIAGNOSTICS=1`.

The file is written atomically with mode `0600` in a mode-`0700` directory. The
snapshot contains no credential, origin, cookie, authentication header, or raw
API response.

## Data integrity rules

- Personal ranges longer than 730 inclusive UTC days are split into adjacent
  windows, while breakdowns beyond a single 730-day window are labeled
  unavailable.
- Additive integer aggregation uses checked arithmetic and rejects overflow.
- Mixed-generation multi-window results are discarded rather than partially
  published.
- Every rendered value carries its queried period and data-through date.
- Last refresh is distinct from data-through.
- Zero or absent budget targets render “no budget configured”, never a `$0`
  limit.
- Empty, unavailable, failed, partial, stale, and setup states are distinct.
