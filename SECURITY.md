# Security Policy

## Supported versions

Security fixes are prepared for the latest `main` revision and the most recent tagged release.

## Reporting a vulnerability

Please report vulnerabilities privately through GitHub Security Advisories rather than opening a public issue. Include reproduction steps, affected platforms, and the expected impact. Do not include credentials or real API responses in the report.

Reports are reviewed promptly. Please avoid public disclosure until maintainers have had a reasonable opportunity to investigate and publish a fix.

## Credential handling

The application uses a dedicated, read-only AIR reporting credential:

- On macOS, the credential is stored in a dedicated Keychain item and read only when needed.
- In development, an owner-only key file can be used with the development key-file workflow. Keep the file outside the repository, restrict its permissions, and configure its location through the documented environment variable or command-line option.
- Never commit credentials, key files, `.env` files, logs containing authentication headers, or real usage data.
- If a credential may have been exposed, rotate it with the reporting service immediately. Deleting a file or removing it from Git history does not revoke access.

Please redact credentials and personal data from all issues, pull requests, test fixtures, and screenshots.
