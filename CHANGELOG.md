# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.1.0] - 2026-12-31

### Added

- EnMaaS-first product positioning across documentation, app display names,
  and widget copy, with a team rollout checklist and placeholder-only origin
  examples in tracked content.
- Origin-bound AIR credentials: explicit origin confirmation, origin-scoped
  Keychain records, one-time legacy migration, fail-closed preflight on any
  environment/config mismatch, and sanitized typed failures across app, CLI,
  and smoke tooling.
- Distribution hardening: the cask loads under real Homebrew loaders with
  EnMaasBar naming, tap-bump validates before editing with rollback, builds
  stage clean with recorded source and toolchain provenance, and the release
  workflow gates on the tag matching a green CI run.
- Real URLSession redirect and TLS contract tests on macOS and Linux proving
  credentials never follow a redirect or reach an unintended endpoint.
- The CLI no longer blocks on standard input for status, help, or invalid
  commands; only a valid `login` reads a bounded credential.
- Generation-scoped widget invalidation: account removal, replacement, and
  origin or authentication changes clear every owned widget snapshot path
  before the new account publishes; reads fail closed; writes are owner-only
  from creation; dev and gallery previews use isolated stores; and
  `enmaas://widget/` links route strictly with warm and cold activation
  verified.
- A shared typed connection model now owns credential test, connect, replace,
  and remove operations as serialized actor-owned mutations: a failed
  candidate never marks a working account stale, save-then-read-failure
  surfaces a distinct recovery state, and automatic refresh starts only with
  a usable authorized connection.
- A first-run setup window guides new installs through confirming the AIR
  origin, opening the AIR Developer Guide at the Personal API key section,
  and securely entering and verifying a personal API key that is saved to
  Keychain only after identity verification; the window auto-opens once,
  respects Skip, and doubles as the reconnect path.
- Settings is organized into four native panes — Connection (origin status,
  Test Connection, developer-guide link, key management, sanitized
  diagnostics), General (login item, menu-bar metric and style, Refresh Now),
  Notifications (authorization-aware budget thresholds with honest
  unavailable-versus-absent states), and About & Privacy (version, build
  revision, and plain-language privacy) — with an app-owned threshold state
  machine that survives concurrent prompts and permission denials.
- Refresh fidelity: the month-to-date overview and the selected-range detail
  carry separate status and coverage, share one identity context per cycle,
  deduplicate identical windows, retain the current MTD data on range-only
  changes, report a real last-successful-refresh time, and suppress monetary
  displays everywhere — menu bar, popover, window, widgets, and CLI —
  whenever a dataset's cost basis is unsupported, while counts survive.
- Added complete publication-ready documentation for architecture, data sources,
  the support matrix, local development, release, and publication history risks.
- Added configurable AIR origin resolution with an environment override, an
  owner-only local JSON file, and a safe tracked placeholder that renders a
  distinct configuration-required state.
- Added native accessibility smoke coverage for opening the dashboard window.

### Changed

- Redesigned the application around a portable Swift core, macOS menu bar,
  popover, dashboard window, desktop widgets, Linux Qt companion, and
  cross-platform CLI.
- Replaced tracked internal origin references with placeholder examples and
  sanitized tracked personal paths, names, and snapshot metadata.

### Removed

- Removed real internal AIR and dashboard hostnames from all tracked files.

### Changed
- Replaced project documentation with an open-source repository stub while preserving credential-safe development guidance.
