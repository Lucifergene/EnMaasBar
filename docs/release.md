# EnMaasBar releases

EnMaasBar is the macOS product. Release artifacts retain the existing
`EnMaaSMenuBar` bundle and archive names, while EnMaaS Companion and `enmaas`
continue to name the Linux and CLI surfaces. This preserves upgrade and
package compatibility.

## Publication audit — 2026-12-31

The current tree contained 158 tracked or intended-to-track files. The
targeted scan found:

```text
high_confidence_secret_hits=0
cookie_pattern_hits=4
tracked_air_origin_hits=0
tracked_dashboard_origin_hits=0
```

All four cookie-pattern hits are legitimate: two tests assert that requests do
not carry a Cookie header, one test model records that assertion, and the
deferred Channel 2 design explicitly requires an in-memory-only browser data
store. No credential value, master key, browser cookie, personal path, personal
name, or snapshot value remains tracked.

The history scan found the AIR origin in 147 reachable revisions and the
deferred dashboard hostname in 118 reachable revisions. The AIR origin first
entered history in commit `bed0a220115200b2404b7cac7f60e2b7f966b524`
(`docs: approved design and implementation plan for EnMaaS menu-bar app`), and
the dashboard hostname first entered history in commit
`c15368d04d4cdcc2ee5d6ebc1f607bae627579e7` (`docs: approved redesign design for
personal AI usage monitor`). See [publication.md](publication.md) for the
recommended fresh-history publication flow.

## Repository setup

Before pushing a release tag, activate a GitHub tag ruleset targeting
`refs/tags/v*`. Restrict tag creation to release maintainers and block
updates and deletions. Use separate rulesets if maintainers need a bypass to
create tags. Enable GitHub's immutable releases setting to enforce protection
of published assets and their tags at the repository level.

## From tag to release

1. Run the local rehearsal below and check that CI is green for the commit to
   release. Push a new annotated `vX.Y.Z` tag for a stable release or an
   annotated `vX.Y.Z-rc.1` tag for a candidate.
2. A tag push matching `v*` queues the release workflow. GitHub reports
   protection through `github.ref_protected`, which the workflow checks before
   it starts any build. A repository-wide concurrency group serializes
   release runs.
3. The workflow builds and verifies the universal ZIP with the embedded
   widget, the Ubuntu 24.04 `amd64` and `arm64` packages, and the four CLI
   archives. The Linux CLI tarballs reuse the binaries exercised by the
   Debian install smoke tests. The notes contain the tag version, Gatekeeper
   assessment, and installation caveats.
4. The release job checks the exact set of seven distributable files, writes
   `SHA256SUMS`, creates a GitHub draft, and uploads all eight assets. It
   compares GitHub's SHA-256 digests against the local bytes, including the
   checksum file, and checks that the release is still a draft.
5. A stable tag publishes automatically after verification. An RC stays an
   unpublished prerelease draft with the latest flag disabled. Any stable
   Homebrew tap update happens afterward in a separate PR and uses the
   published stable version and checksums.

## Local rehearsal

Run on macOS with the Swift and macOS SDK toolchain plus a running Podman
machine that can execute Ubuntu 24.04 containers for both architectures.

```sh
scripts/release-dry-run.sh v0.0.0-rc.1
```

The script runs the app, Debian, and CLI build steps used in Actions. It also
runs the Debian install, upgrade, and purge smoke tests. It saves the generated
notes and manifest in a fresh directory under `dist/` and prints the SHA-256
digest of each planned upload. The tag argument names this local dry run.

## Task 21 full local verification — 2026-12-31

All commands below ran from this worktree. The local reporting key and real
origin were read only from owner-only files and were never printed.

### Swift

```text
swift test → exit 0
Build complete! (0.35 sec)
✔ Test run with 9 tests in 1 suite passed after 0.007 seconds.
✔ Test run with 70 tests in 9 suites passed after 0.010 seconds.
✔ Test run with 101 tests in 13 suites passed after 0.067 seconds.
✔ Test run with 11 tests in 1 suite passed after 0.014 seconds.
```

### macOS app and native UI

```text
bash scripts/build-app.sh --install-dir /Applications → exit 0
Build complete! (10.69 sec)
Architectures ... EnMaaSMenuBar are: x86_64 arm64
Architectures ... EnMaaSWidget are: x86_64 arm64
Installed /Applications/EnMaaSMenuBar.app

swift scripts/ui-smoke.swift --open → exit 0
ui_smoke=verified open panel=true window=false ready=1 required=EST. SPEND errors= windows=1 heights=540

swift scripts/ui-smoke.swift --window → exit 0
ui_smoke=verified window panel=true window=true ready=0 required=EST. SPEND errors= windows=2 heights=540,588
```

The previously installed app was quit first and moved to Trash before the new
bundle was installed.

### Live reporting and widget

```text
bash scripts/test-live-reporting.sh → exit 0
path=/api/v1/me http=200
path=/api/v1/ai/enmaas/my-activity http=200
path=/api/v1/ai/enmaas/models http=200
path=/api/v1/ai/enmaas/providers http=200
path=/api/v1/ai/enmaas/daily http=200
range=default result=ok
range=recent result=ok

widget_snapshot=present mode=600
widget_render=verified
```

The placed widget rendered the EnMaaS label, a usage metric label, and a data
marker on the desktop layer. Widget data values are intentionally not recorded.

### Linux and packages

```text
podman swift build --scratch-path /tmp/enmaas-task21-scratch → exit 0
Build complete! (3.14s)

build-debs.sh → exit 0 for 0.1.0-1 and 0.1.0-2 on amd64 and arm64
verify-debs.sh → exit 0 for amd64 and arm64
state=needs_setup spend=no data data_through=unavailable
0.1.0-2

packaging/homebrew-tap/tests/tap_contract.sh → exit 0
Homebrew tap contract passed
```

### Release dry run

```text
scripts/release-dry-run.sh v0.1.0-rc.1 → exit 0
spctl exit status: 3
```

The expected eight-asset manifest was:

```text
742741da5320a8e04cd6cfae0e149cf1d66553aa6b8869a566075d84f8c03c0e  EnMaaSMenuBar-v0.1.0-rc.1-macos-universal.zip
4c1594e190f95558478114acd280b136eae57b5b618f416231424c88a30d5e4a  enmaas-companion-v0.1.0-rc.1-linux-amd64.deb
9c239e0cfee613889cf9c543a40be7b74c62a47280f15532944c4715b38680dc  enmaas-companion-v0.1.0-rc.1-linux-arm64.deb
e58e66cc3231898a543304f597a6b75ca50e236d555f207f4d70629b03a21d0c  enmaas-v0.1.0-rc.1-linux-arm64.tar.gz
13b4b3fcd62d8a5769fa02354f62aec3b485f01b312436f291344132a208871a  enmaas-v0.1.0-rc.1-linux-x86_64.tar.gz
d80bc78ee1ca92cc163e4c28506df0019cfa6d98602ff25dbec14edb2b77d23b  enmaas-v0.1.0-rc.1-macos-arm64.tar.gz
f4f370cd7b2116ca694588bbfe0dde41b61dc5fc3d13d694c493181ae6ed9ea7  enmaas-v0.1.0-rc.1-macos-x86_64.tar.gz
88ffe9edccd3e65cdb1b8b0d9c60a10d5309da31d6ef33997866f3c29736eaf5  SHA256SUMS
```

### Local result on 2026-12-31

The `v0.0.0-rc.1` rehearsal resumed after the verified amd64 package and
completed the remaining release steps. Both Debian packages passed installation,
an offscreen launch, an upgrade, and a purge on Ubuntu 24.04. The universal app
and embedded widget passed bundle and signature verification, and
`spctl -a -vv` returned `EnMaaSMenuBar.app: rejected` with exit status `3`.

```text
3de6e8dec5c469b3b7dfd9f7436339241af42f1ab2994526b2f538abf517be07  EnMaaSMenuBar-v0.0.0-rc.1-macos-universal.zip
47f79054e9448eda48e425a981b39f8d090ffd235be2b8e0a0465f7397d7d5b9  enmaas-companion-v0.0.0-rc.1-linux-amd64.deb
2132acf27a76cdd6d2bc56935d7842211daca91c4f000e70a7a9a94ee5ef511b  enmaas-companion-v0.0.0-rc.1-linux-arm64.deb
d74a025b0c7e111f865acfc2cfcd3c9ab370f98a97461794705cbdff35c51652  enmaas-v0.0.0-rc.1-linux-arm64.tar.gz
62eb92897a1ecdaabc19e47da0309f54ef25dde14fd61abd51e0e6fe1637b74c  enmaas-v0.0.0-rc.1-linux-x86_64.tar.gz
0073e420cda6a79aff15c8a2e0a62c637257acad63f80ed2dae6e1f358373d75  enmaas-v0.0.0-rc.1-macos-arm64.tar.gz
c8c2fbc8b6ad50fd860042ca2b6379f38117f8334ef73b502bc7a715e6cfcda4  enmaas-v0.0.0-rc.1-macos-x86_64.tar.gz
e5d49447c302ee62c9f54d0f6d35fb7822005b8e4bfd82865f233d9a955244d1  SHA256SUMS
```

## GitHub rehearsal

After the repository is published and the tag rulesets are active, use a new
RC tag at the reviewed commit. With the repository in `repo` and the tag in
`tag`, run the following commands from the checkout.

```sh
repo=OWNER/REPOSITORY
tag=v0.1.0-rc.1
git tag -a "$tag" -m "Release rehearsal $tag"
git push origin "refs/tags/$tag"
```

Check the Actions run and its final draft verification step. A release
maintainer with access to the draft can download and verify it.

```sh
gh release view "$tag" --repo "$repo" --json isDraft,isPrerelease \
  | jq -e '.isDraft and .isPrerelease'
assets="$(mktemp -d)"
gh release download "$tag" --repo "$repo" --dir "$assets"
scripts/release-artifacts.sh verify "$tag" "$assets"
```

Expect `true` from the first command. Check the notes and leave the RC draft
unpublished.

## Recovery

- If a run fails before a draft exists, fix the cause and rerun the workflow.
- For an incomplete draft, confirm `isDraft` is true with `gh release view`.
  Delete only that draft release while preserving its tag, then rerun all
  jobs. The release job refuses any existing release for the tag.
- If a source fix is needed, tag the fix with a new RC or patch version.
  For a faulty published release, preserve its tag and every asset, document
  the issue, and ship a new patch release. The stable tap can use an earlier
  known-good version and its existing checksums while the fix is prepared.

## macOS installation

Verify the ZIP against `SHA256SUMS` before extracting it. Move
`EnMaaSMenuBar.app` to Applications and complete the macOS-specific first-open
flow before entering AIR credentials. Try right-clicking the app and choosing
**Open**. If Gatekeeper blocks the ad-hoc signature, run
`xattr -d com.apple.quarantine /Applications/EnMaaSMenuBar.app` for this app,
then open it again. Managed Macs may prohibit this override; follow the
organization's installation policy instead.

Only after first launch is allowed, connect the personal AIR reporting key. The
verified Homebrew path is:

```sh
brew tap Lucifergene/tap
brew install --cask enmaas-menubar
```

After a cask upgrade, open the newly installed app once to register its
embedded widget extension. Remove and re-add a placed widget if it disappears
or continues to show the old version.

## Homebrew evidence and ownership

The cask commands above are the only install path documented as verified. A
release owner must verify the live tap and hosted assets before broad
distribution. Formula install and upgrade evidence remains pending, so no
formula install command is documented until that path is verified.
