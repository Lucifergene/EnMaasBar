#!/usr/bin/env bash
set -euo pipefail

repo_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)
tap_dir=$repo_root/packaging/homebrew-tap
cask_file=$tap_dir/Casks/enmaas-menubar.rb
formula_file=$tap_dir/Formula/enmaas.rb
bump_script=$repo_root/scripts/tap-bump.sh
contract_dir=$repo_root/.build/tap-contract
mkdir -p "$contract_dir"
fixture=$(mktemp -d "$contract_dir/fixture.XXXXXX")
tap_copy=$(mktemp -d "$contract_dir/tap.XXXXXX")

fail() {
  printf '%s\n' "$*" >&2
  exit 1
}

assert_rejected() {
  local description=$1
  local pattern=$2
  shift 2
  local output
  if output=$("$@" 2>&1); then
    printf '%s\n' "$output" >&2
    fail "Expected failure, but succeeded: $description"
  fi
  printf '%s\n' "$output" >&2
  grep -q "$pattern" <<< "$output" ||
    fail "Expected $description to mention: $pattern"
}

test -f "$cask_file" || fail "Missing cask: $cask_file"
test -f "$formula_file" || fail "Missing formula: $formula_file"
test -x "$bump_script" || fail "Missing executable bump script: $bump_script"

ruby -c "$cask_file" >/dev/null
ruby -c "$formula_file" >/dev/null
bash -n "$bump_script"

load_homebrew_cask() {
  brew ruby -e 'require "cask"
    cask = Cask::CaskLoader.from_path(ARGV.fetch(0))
    puts cask.token
    puts cask.name.first
    puts cask.desc
    puts cask.depends_on.macos.version.to_s' "$1"
}

load_homebrew_formula() {
  brew ruby -e 'require "formula"
    formula = Formulary.from_path(ARGV.fetch(0))
    puts formula.name
    puts formula.desc
    puts formula.license
    macos_requirement = formula.requirements.find { |requirement| requirement.name == "macos" }
    puts macos_requirement&.version.to_s' "$1"
}

expected_cask_metadata=$'enmaas-menubar\nEnMaasBar\nPersonal EnMaaS usage and budget monitor\n14'
[[ "$(load_homebrew_cask "$cask_file")" == "$expected_cask_metadata" ]] ||
  fail "Homebrew cask template metadata is incorrect or unloadable"

expected_formula_metadata=$'enmaas\nPersonal EnMaaS usage CLI\nApache-2.0\n14'
[[ "$(load_homebrew_formula "$formula_file")" == "$expected_formula_metadata" ]] ||
  fail "Homebrew formula template metadata is incorrect or unloadable"

grep -q '^github_repo = "Lucifergene/EnMaasBar"$' "$cask_file"
grep -q '^[[:space:]]*GITHUB_REPO = "Lucifergene/EnMaasBar"\.freeze$' "$formula_file"
grep -q ':no_check' "$cask_file" && fail "Cask uses forbidden :no_check"
grep -q ':no_check' "$formula_file" && fail "Formula uses forbidden :no_check"

grep -q 'sha256 "[0-9a-f]\{64\}"' "$cask_file"
grep -q 'sha256 "[0-9a-f]\{64\}"' "$formula_file"
grep -q 'EnMaaSMenuBar-v#{version}-macos-universal.zip' "$cask_file"
grep -q 'depends_on macos: :sonoma' "$cask_file"
grep -q 'app "EnMaaSMenuBar.app"' "$cask_file"
grep -q 'xattr -d com.apple.quarantine /Applications/EnMaaSMenuBar.app' "$cask_file"

for arch in macos-arm64 macos-x86_64 linux-x86_64 linux-arm64; do
  grep -q "enmaas-v#{version}-$arch.tar.gz" "$formula_file"
done
grep -q 'test do' "$formula_file"
grep -q 'usage: enmaas status' "$formula_file"

grep -q 'brew audit --strict --online' "$bump_script"
grep -q 'release-artifacts.sh' "$bump_script"

mkdir -p "$tap_copy/Casks" "$tap_copy/Formula"
cp "$cask_file" "$tap_copy/Casks/enmaas-menubar.rb"
cp "$formula_file" "$tap_copy/Formula/enmaas.rb"

tag=v0.1.0
assets=(
  "EnMaaSMenuBar-$tag-macos-universal.zip"
  "enmaas-companion-$tag-linux-amd64.deb"
  "enmaas-companion-$tag-linux-arm64.deb"
  "enmaas-$tag-macos-arm64.tar.gz"
  "enmaas-$tag-macos-x86_64.tar.gz"
  "enmaas-$tag-linux-x86_64.tar.gz"
  "enmaas-$tag-linux-arm64.tar.gz"
)
for asset in "${assets[@]}"; do
  printf '%s\n' "$asset" > "$fixture/$asset"
done
(
  cd "$fixture"
  while IFS= read -r asset; do
    shasum -a 256 "$asset"
  done < <(printf '%s\n' "${assets[@]}" | LC_ALL=C sort) > SHA256SUMS
)

run_bump() {
  "$bump_script" \
    --tag "$1" \
    --repo example/enmaas \
    --manifest-dir "$fixture" \
    --tap-dir "$tap_copy" \
    --skip-audit
}

partial_tap=$(mktemp -d "$repo_root/.build/tap-contract/partial.XXXXXX")
mkdir -p "$partial_tap/Casks" "$partial_tap/Formula"
cp "$cask_file" "$partial_tap/Casks/enmaas-menubar.rb"
cp "$formula_file" "$partial_tap/Formula/enmaas.rb"
perl -0pi -e 's/(  homepage "[^\n]*"\n)/$1\n  license "Apache-2.0"\n/' \
  "$partial_tap/Casks/enmaas-menubar.rb"
grep -q '^  license "Apache-2\.0"$' "$partial_tap/Casks/enmaas-menubar.rb" ||
  fail "Could not create broken cask fixture"
cp "$partial_tap/Casks/enmaas-menubar.rb" "$partial_tap/cask.before"
cp "$partial_tap/Formula/enmaas.rb" "$partial_tap/formula.before"
set +e
partial_output=$("$bump_script" \
  --tag "$tag" \
  --repo example/enmaas \
  --manifest-dir "$fixture" \
  --tap-dir "$partial_tap" \
  --skip-audit 2>&1)
partial_status=$?
set -e
[[ "$partial_status" -ne 0 ]] ||
  fail "Bump script accepted an unloadable target cask"
printf '%s\n' "$partial_output" >&2
grep -q "undefined method 'license'" <<< "$partial_output" ||
  fail "Bump script did not report the loader failure"
cmp -s "$partial_tap/cask.before" "$partial_tap/Casks/enmaas-menubar.rb" ||
  fail "Bump script partially edited the cask before loader failure"
cmp -s "$partial_tap/formula.before" "$partial_tap/Formula/enmaas.rb" ||
  fail "Bump script partially edited the formula before loader failure"

run_bump "$tag" >/dev/null

updated_cask=$tap_copy/Casks/enmaas-menubar.rb
updated_formula=$tap_copy/Formula/enmaas.rb
grep -q '^[[:space:]]*version "0\.1\.0"$' "$updated_cask"
grep -q '^[[:space:]]*version "0\.1\.0"$' "$updated_formula"
grep -q '^github_repo = "example/enmaas"$' "$updated_cask"
grep -q '^[[:space:]]*GITHUB_REPO = "example/enmaas"\.freeze$' "$updated_formula"

zip_sha=$(awk '$2 == "EnMaaSMenuBar-v0.1.0-macos-universal.zip" { print $1 }' "$fixture/SHA256SUMS")
grep -q "sha256 \"$zip_sha\"" "$updated_cask"

for arch in macos-arm64 macos-x86_64 linux-x86_64 linux-arm64; do
  asset="enmaas-v0.1.0-$arch.tar.gz"
  checksum=$(awk -v name="$asset" '$2 == name { print $1 }' "$fixture/SHA256SUMS")
  [[ -n "$checksum" ]] || fail "Missing checksum for $asset"
  count=$(grep -c "sha256 \"$checksum\"" "$updated_formula")
  [[ "$count" == 1 ]] || fail "Expected one $arch checksum in formula, found $count"
done

first_cask=$tap_copy/Casks/enmaas-menubar.rb.first
first_formula=$tap_copy/Formula/enmaas.rb.first
cp "$updated_cask" "$first_cask"
cp "$updated_formula" "$first_formula"
run_bump "$tag" >/dev/null
cmp -s "$first_cask" "$updated_cask" ||
  fail "Bump script is not idempotent for the cask"
cmp -s "$first_formula" "$updated_formula" ||
  fail "Bump script is not idempotent for the formula"

assert_rejected 'prerelease rejection' 'stable release tag' run_bump v0.1.0-rc.1

fixture_missing=$(mktemp -d "$repo_root/.build/tap-contract/missing.XXXXXX")
for asset in "${assets[@]}"; do
  if [[ "$asset" == "EnMaaSMenuBar-v0.1.0-macos-universal.zip" ]]; then
    continue
  fi
  cp "$fixture/$asset" "$fixture_missing/$asset"
done
cp "$fixture/SHA256SUMS" "$fixture_missing/SHA256SUMS"
assert_rejected 'missing artifact rejection' 'EnMaaSMenuBar-v0.1.0-macos-universal.zip' \
  "$bump_script" --tag "$tag" --repo example/enmaas --manifest-dir "$fixture_missing" --tap-dir "$tap_copy" --skip-audit

fixture_mismatch=$(mktemp -d "$repo_root/.build/tap-contract/mismatch.XXXXXX")
for asset in "${assets[@]}"; do
  cp "$fixture/$asset" "$fixture_mismatch/$asset"
done
cp "$fixture/SHA256SUMS" "$fixture_mismatch/SHA256SUMS"
printf '%s\n' '0000000000000000000000000000000000000000000000000000000000000000  EnMaaSMenuBar-v0.1.0-macos-universal.zip' >> "$fixture_mismatch/SHA256SUMS"
assert_rejected 'checksum mismatch rejection' 'EnMaaSMenuBar-v0.1.0-macos-universal.zip' \
  "$bump_script" --tag "$tag" --repo example/enmaas --manifest-dir "$fixture_mismatch" --tap-dir "$tap_copy" --skip-audit

printf '%s\n' 'Homebrew tap contract passed'
