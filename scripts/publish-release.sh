#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
tag="${1:?Pass the tag}"
assets="${2:?Pass the assets directory}"
notes="${3:?Pass the release notes file}"
endpoint="repos/${GH_REPO:?Set GH_REPO}/releases"

"$ROOT/scripts/release-artifacts.sh" verify "$tag" "$assets"
[[ -s "$notes" ]]

existing="$(gh api --paginate "$endpoint?per_page=100" |
  jq -sr --arg tag "$tag" '.[][] | select(.tag_name == $tag) | .id')"
if [[ -n "$existing" ]]; then
  printf 'A release already exists for %s. See docs/release.md for recovery.\n' "$tag" >&2
  exit 1
fi

prerelease=false
flags=(--draft --verify-tag)
if [[ "$tag" == *-rc* ]]; then
  prerelease=true
  flags+=(--prerelease --latest=false)
fi

# Create the draft first so an asset upload failure leaves it unpublished.
gh release create "$tag" "${flags[@]}" --title "EnMaasBar $tag" --notes-file "$notes"
gh release upload "$tag" "$assets"/*

# Compare GitHub's digests for the uploaded bytes, including SHA256SUMS itself,
# against the verified local files. Require the exact asset set on the draft.
release="$(gh api --paginate "$endpoint?per_page=100" |
  jq -se --arg tag "$tag" --argjson prerelease "$prerelease" '
    [.[][] | select(.tag_name == $tag)]
    | select(length == 1)
    | .[0]
    | select(.draft and .prerelease == $prerelease)
  ')"
release_id="$(jq -er '.id' <<< "$release")"
remote="$(gh api --paginate "$endpoint/$release_id/assets?per_page=100" |
  jq -se '
    [.[][]]
    | select(all(.[]; .state == "uploaded" and (.digest | strings | test("^sha256:[a-f0-9]{64}$"))))
    | .[] | "\(.digest | ltrimstr("sha256:"))  \(.name)"
  ' -r | LC_ALL=C sort)"
expected="$(cd "$assets" && { cat SHA256SUMS; shasum -a 256 SHA256SUMS; } | LC_ALL=C sort)"
diff -u <(printf '%s\n' "$expected") <(printf '%s\n' "$remote")
printf 'Verified every uploaded asset for %s.\n' "$tag"

if [[ "$prerelease" == true ]]; then
  printf 'Prerelease %s is ready for review as a draft.\n' "$tag"
else
  gh release edit "$tag" --verify-tag --draft=false
fi
