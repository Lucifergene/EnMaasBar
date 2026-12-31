#!/usr/bin/env bash
set -euo pipefail

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo_root=$(cd "$script_dir/../../.." && pwd)
arch=${DEB_ARCH:-amd64}
version=${DEB_VERSION:-0.1.0-1}
upgrade_version=${DEB_UPGRADE_VERSION:-0.1.0-2}
deb_path=$repo_root/dist/linux/enmaas-companion_${version}_${arch}.deb
upgrade_deb_path=$repo_root/dist/linux/enmaas-companion_${upgrade_version}_${arch}.deb

test -f "$deb_path"
test -f "$upgrade_deb_path"

podman run --rm --platform "linux/$arch" \
    -v "$repo_root":/work -w /work \
    ubuntu:24.04 bash -lc '
        set -euo pipefail
        export DEBIAN_FRONTEND=noninteractive
        apt-get update
        apt-get install -y --no-install-recommends desktop-file-utils
        apt-get install -y --no-install-recommends \
            /work/dist/linux/enmaas-companion_'"${version}"'_'"${arch}"'.deb
        test -x /usr/bin/enmaas-companion
        test -x /usr/libexec/enmaas
        test -L /usr/bin/enmaas
        desktop-file-validate /usr/share/applications/io.enmaas.EnMaaSCompanion.desktop
        QT_QPA_PLATFORM=offscreen ENMAAS_CLI=/usr/bin/enmaas /usr/bin/enmaas-companion --once \
            > /tmp/companion.log 2>&1 || true
        grep -F "state=needs_setup" /tmp/companion.log
        apt-get install -y --no-install-recommends \
            /work/dist/linux/enmaas-companion_'"${upgrade_version}"'_'"${arch}"'.deb
        dpkg-query -W -f="\${Version}\n" enmaas-companion
        apt-get upgrade -y
        apt-get purge -y enmaas-companion
        apt-get autoremove -y
        if dpkg-query -W enmaas-companion >/dev/null 2>&1; then
            echo "Package remains installed after purge" >&2
            exit 1
        fi
        if find /usr -name "enmaas-companion*" -print -quit | grep -q .; then
            echo "Files remain after purge" >&2
            exit 1
        fi
    '
