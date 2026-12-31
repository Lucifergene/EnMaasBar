# Contributing to EnMaasBar, EnMaaS Companion, and `enmaas`

Thanks for considering a contribution.

## Development setup

- macOS 14 or newer with Swift 6 for EnMaasBar.
- Ubuntu 24.04 (x64 or arm64) with Swift 6 for core, `enmaas` CLI, and EnMaaS
  Companion development.
- No third-party Swift dependencies are required.

## Swift style

- Follow the [Swift API Design Guidelines](https://www.swift.org/documentation/api-design-guidelines/).
- Use explicit access levels, `Sendable` conformance where required, and platform-specific imports only behind availability or `canImport` guards.
- Keep shared core code portable; do not use macOS-only frameworks in `EnMaaSCore`.
- Prefer focused, deterministic tests with synthetic fixtures. Do not add live network calls to unit tests.

## Testing requirement

Run the complete test suite before requesting review:

```sh
swift test
```

All existing and new tests must pass. For macOS application changes, also run the packaging smoke:

```sh
bash scripts/build-app.sh
```

## Commits and sign-off

Use [Conventional Commits](https://www.conventionalcommits.org/en/v1.0.0/) with a concise, imperative summary, for example:

```text
fix: clamp retry-after header to 300 seconds
```

Every commit must include a Developer Certificate of Origin sign-off:

```text
Signed-off-by: Your Name <you@example.com>
```

Create it automatically with `git commit -s`, or add the line manually. The sign-off certifies that you have the right to submit the contribution under the project license.

## Pull requests

Keep changes focused and describe user-visible behavior as well as implementation details. Include test evidence and mention any platform-specific verification you performed. Do not commit credentials, local origin values, logs, screenshots that contain private data, or other secrets.

Use only `https://air-reporting.example.internal` in tracked examples. Real
AIR origins belong in owner-only local configuration received through a trusted
internal channel.
