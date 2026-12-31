# EnMaasBar Security Policy

## Supported versions

Security fixes are prepared for the latest `main` revision and the most recent tagged release.

## Reporting a vulnerability

Please report vulnerabilities privately through GitHub Security Advisories rather than opening a public issue. Include reproduction steps, affected product surface (EnMaasBar, EnMaaS Companion, or `enmaas`), and the expected impact. Do not include credentials, origins, account identities, or real API responses in the report.

Reports are reviewed promptly. Please avoid public disclosure until maintainers have had a reasonable opportunity to investigate and publish a fix.

## Credential handling

EnMaasBar, EnMaaS Companion, and `enmaas` use a dedicated, read-only AIR
reporting credential:

- On macOS, the credential is stored in a dedicated Keychain item and read only when needed.
- In development, an owner-only key file can be used with the development key-file workflow. Keep the file outside the repository, restrict its permissions, and configure its location through the documented environment variable or command-line option.
- On Linux, the CLI stores an owner-only credential file and reads the key from standard input.
- The reporting key is separate from the EnMaaS inference master key. None of the applications creates, reveals, rotates, or revokes an AIR key.
- Each user supplies their own personal key and sees only their own usage. Shared reporting remains in AIR.
- Widgets and the Linux companion render local usage projections only; they do not receive credentials, cookies, authentication headers, or raw API responses.
- Never commit credentials, key files, `.env` files, logs containing authentication headers, or real usage data.
- If a credential may have been exposed, rotate it with the reporting service immediately. Deleting a file or removing it from Git history does not revoke access.

## Origin, host binding, and redirects

- The AIR origin is deployment configuration. Receive the official HTTPS origin from the AIR service owner through a trusted internal channel. Tracked examples use only `https://air-reporting.example.internal`.
- Environment variables and local configuration select the effective origin; they do not by themselves prove that a host is the organization's AIR service.
- Do not reuse a key verified against one origin for a different origin.
- Requests use HTTPS, disable cookies, bypass local caches, and reject redirects to a different origin without forwarding the reporting key.

If a configured origin changes, stop and confirm it with the AIR service owner before authenticating again.

Please redact credentials and personal data from all issues, pull requests, test fixtures, and screenshots.
