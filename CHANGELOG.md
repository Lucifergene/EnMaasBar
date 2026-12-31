# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.0.1] - 2026-12-31

### Fixed

- Rebuilt all widget layouts (My Overview, Model Mix, Daily Trend, Personal
  Dashboard) across every size class and state: no more clipped headers,
  footers, or charts; no overlap; container-relative layouts that respect
  WidgetKit margins; distinct missing-day, reported-zero, and partial-day
  marks with a chart baseline; "Peak so far" honesty for partial peaks;
  readable monochrome rendering; one-line title policy; fitted legends.
- The widget snapshot contract is unchanged; no data-source changes.

## [1.0.0] - 2026-12-31

### Added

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
