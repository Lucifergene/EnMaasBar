# EnMaaS Companion Debian packaging

Build, install, upgrade, and remove Ubuntu 24.04 packages for EnMaaS Companion,
the Linux Qt counterpart to EnMaasBar. The packages retain the existing
`enmaas-companion`, `enmaas`, and `io.enmaas.EnMaaSCompanion` identifiers for
compatibility.

## Build

```sh
DEB_VERSION='0.1.0-1' DEB_ARCHES='amd64 arm64' \
  Integrations/Linux/packaging/build-debs.sh

DEB_VERSION='0.1.0-2' DEB_ARCHES='amd64 arm64' \
  Integrations/Linux/packaging/build-debs.sh
```

The script builds:

- `dist/linux/enmaas-companion_0.1.0-1_amd64.deb`
- `dist/linux/enmaas-companion_0.1.0-1_arm64.deb`
- `dist/linux/enmaas-companion_0.1.0-2_amd64.deb`
- `dist/linux/enmaas-companion_0.1.0-2_arm64.deb`

Each package contains:

- `/usr/bin/enmaas-companion`
- `/usr/bin/enmaas` (symlink to `/usr/libexec/enmaas`)
- `/usr/libexec/enmaas`
- `/usr/share/applications/io.enmaas.EnMaaSCompanion.desktop`
- SVG and 16×16 PNG icons under `/usr/share/icons/hicolor`

APT resolves the runtime dependencies listed in `debian/control`, including
Ubuntu 24.04’s system Qt 6 and libcurl packages.

Each generated `DEBIAN/control` stamps `Architecture: amd64` or
`Architecture: arm64`; the source template keeps `Architecture: any` only as
the template default.

## Clean-host verification

For one architecture:

```sh
DEB_ARCH=amd64 DEB_VERSION=0.1.0-1 DEB_UPGRADE_VERSION=0.1.0-2 \
  Integrations/Linux/packaging/verify-debs.sh

DEB_ARCH=arm64 DEB_VERSION=0.1.0-1 DEB_UPGRADE_VERSION=0.1.0-2 \
  Integrations/Linux/packaging/verify-debs.sh
```

The verifier performs, in a fresh `ubuntu:24.04` container:

1. APT dependency resolution and package installation.
2. `.desktop` validation and an offscreen `--once` launch.
3. Upgrade to a newer local `.deb`.
4. `apt-get upgrade`.
5. Full purge and autoremove, then a check that no package files remain.

Run it once for each architecture by setting `DEB_ARCH=amd64` and
`DEB_ARCH=arm64`.

### Verified outcomes

Both architecture runs used fresh `ubuntu:24.04` containers and passed with
`--no-install-recommends` so only the package’s declared dependencies were
installed:

- **amd64:** `1 upgraded, 0 newly installed, 0 to remove` when moving from
  `0.1.0-1` to `0.1.0-2`; the installed version printed `0.1.0-2`, the
  offscreen companion printed
  `state=needs_setup spend=no data data_through=unavailable`, and purge followed
  by `apt-get autoremove` removed the package and its dependencies with no
  `enmaas-companion*` residue under `/usr`.
- **arm64:** the same sequence passed, including the version upgrade to
  `0.1.0-2`, the same credentials-setup launch line, and a clean purge with no
  remaining package files.
