#!/usr/bin/env bash
set -euo pipefail

packaging_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
build_script=$packaging_dir/build-debs.sh
verify_script=$packaging_dir/verify-debs.sh
control_file=$packaging_dir/debian/control

test -x "$build_script"
test -x "$verify_script"
test -f "$control_file"
test -f "$packaging_dir/README.md"

bash -n "$build_script"
bash -n "$verify_script"

grep -q '^Package: enmaas-companion$' "$control_file"
grep -q '^Version: 0\.1\.0-1$' "$control_file"
grep -q '^Architecture: any$' "$control_file"
grep -q 'libqt6core6t64' "$control_file"
grep -q 'libqt6gui6t64' "$control_file"
grep -q 'libqt6widgets6t64' "$control_file"
grep -q 'qt6-qpa-plugins' "$control_file"
grep -q 'qt6-wayland' "$control_file"
grep -q 'libcurl4t64' "$control_file"

grep -q 'arches=.*amd64.*arm64' "$build_script"
grep -q -- '--platform "linux/$arch"' "$build_script"
grep -q 'swift build -c release --product enmaas --scratch-path' "$build_script"
grep -q 'dpkg-deb --root-owner-group --build' "$build_script"
grep -q 'apt-get install' "$verify_script"
grep -q 'apt-get upgrade' "$verify_script"
grep -q 'apt-get purge' "$verify_script"

printf '%s\n' 'Packaging contract passed'
