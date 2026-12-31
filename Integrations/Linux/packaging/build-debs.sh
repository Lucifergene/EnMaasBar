#!/usr/bin/env bash
set -euo pipefail

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo_root=$(cd "$script_dir/../../.." && pwd)
packaging_dir=$repo_root/Integrations/Linux/packaging
output_dir=$repo_root/dist/linux
version=${DEB_VERSION:-0.1.0-1}
arches=${DEB_ARCHES:-"amd64 arm64"}
source_date_epoch=${SOURCE_DATE_EPOCH:-$(git -C "$repo_root" log -1 --format=%ct)}
host_uid=$(id -u)
host_gid=$(id -g)

if [[ -z "$version" || -z "$arches" ]]; then
    echo "DEB_VERSION and DEB_ARCHES must not be empty" >&2
    exit 2
fi

mkdir -p "$output_dir"
SOURCE_DATE_EPOCH=$source_date_epoch
export SOURCE_DATE_EPOCH

for arch in $arches; do
    if [[ "$arch" != amd64 && "$arch" != arm64 ]]; then
        echo "Unsupported architecture: $arch" >&2
        exit 2
    fi

    image_tag=enmaas-linux-packager:24.04-$arch
    stage_dir=$(mktemp -d "$output_dir/staging-$arch.XXXXXX")
    stage_name=${stage_dir##*/}
    deb_path=$output_dir/enmaas-companion_${version}_${arch}.deb

    mkdir -p \
        "$stage_dir/DEBIAN" \
        "$stage_dir/usr/bin" \
        "$stage_dir/usr/libexec" \
        "$stage_dir/usr/share/applications" \
        "$stage_dir/usr/share/icons/hicolor/scalable/apps" \
        "$stage_dir/usr/share/icons/hicolor/16x16/apps"

    sed \
        -e "s/^Version: .*/Version: $version/" \
        -e "s/^Architecture: .*/Architecture: $arch/" \
        "$packaging_dir/debian/control" > "$stage_dir/DEBIAN/control"
    cp "$packaging_dir/debian/changelog" "$stage_dir/DEBIAN/changelog"
    cp "$packaging_dir/debian/copyright" "$stage_dir/DEBIAN/copyright"

    cp "$repo_root/Integrations/Linux/io.enmaas.EnMaaSCompanion.desktop" \
        "$stage_dir/usr/share/applications/io.enmaas.EnMaaSCompanion.desktop"
    cp "$repo_root"/Integrations/Linux/icons/enmaas-companion{,-ok,-stale,-error}.svg \
        "$stage_dir/usr/share/icons/hicolor/scalable/apps/"
    cp "$repo_root"/Integrations/Linux/icons/enmaas-companion{,-ok,-stale,-error}.png \
        "$stage_dir/usr/share/icons/hicolor/16x16/apps/"
    ln -s ../libexec/enmaas "$stage_dir/usr/bin/enmaas"

    podman build --platform "linux/$arch" -t "$image_tag" \
        "$repo_root/Integrations/Linux"

    podman run --rm --platform "linux/$arch" \
        -v "$repo_root":/work -w /work \
        -e SOURCE_DATE_EPOCH \
        -e STAGE_NAME="$stage_name" \
        "$image_tag" bash -lc '
            set -euo pipefail
            cmake -S Integrations/Linux -B /tmp/qt-build -DCMAKE_BUILD_TYPE=Release
            cmake --build /tmp/qt-build --target enmaas-companion
            cp /tmp/qt-build/enmaas-companion \
               /work/dist/linux/$STAGE_NAME/usr/bin/enmaas-companion
        '

    podman run --rm --platform "linux/$arch" \
        -v "$repo_root":/work -w /work \
        -e STAGE_NAME="$stage_name" \
        docker.io/library/swift:6.2.4-noble@sha256:0c3cb5ee1d26d362bed002529027e9eda5389bd67319a2bb0734ede78be6e122 bash -lc '
            set -euo pipefail
            swift build -c release --product enmaas --scratch-path /tmp/enmaas-swift \
                --static-swift-stdlib
            cp /tmp/enmaas-swift/release/enmaas \
               /work/dist/linux/$STAGE_NAME/usr/libexec/enmaas
        '

    podman run --rm --platform "linux/$arch" \
        -v "$repo_root":/work -w /work \
        -e SOURCE_DATE_EPOCH \
        -e STAGE_NAME="$stage_name" \
        "$image_tag" bash -lc '
            set -euo pipefail
            stage=/work/dist/linux/$STAGE_NAME
            find "$stage" -exec touch -d "@${SOURCE_DATE_EPOCH}" {} +
            dpkg-deb --root-owner-group --build \
                "$stage" \
                /work/dist/linux/enmaas-companion_'"${version}"'_'"${arch}"'.deb
            chown -R '"$host_uid"':'"$host_gid"' "$stage" \
                /work/dist/linux/enmaas-companion_'"${version}"'_'"${arch}"'.deb
        '

    dpkg_info=$(podman run --rm --platform "linux/$arch" \
        -v "$repo_root":/work -w /work \
        "$image_tag" dpkg-deb --info \
            "/work/dist/linux/enmaas-companion_${version}_${arch}.deb")
    printf '%s\n' "$dpkg_info" > "$output_dir/enmaas-companion_${version}_${arch}.deb.info"
    printf 'Built %s\n' "$deb_path"
done
