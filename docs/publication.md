# EnMaasBar publication audit and options

This repository is locally publish-ready, but it has **no configured remote**.
Hosted CI, remote state, and live-tap state require a publication decision and
are intentionally not audited from this task.

As of 2026-12-31, the public/private repository and sanitized-history choice
has not been authorized. The current worktree has no configured remote, so its
remote and live-tap state are not verified here. User documentation presents
only the approved verified path, `brew tap Lucifergene/tap` followed by
`brew install --cask enmaas-menubar`; other distribution claims remain pending
until independently verified.

## Audit scope

The pre-publication audit covered:

- all currently tracked files;
- secrets and credential-like assignments;
- cookies and browser-session material;
- personal usage values and screenshots;
- internal AIR and dashboard hostnames;
- all commits reachable from the current branch.

The current audit result is recorded in [release.md](release.md). The affected
historical values are not repeated here.

## Current-history finding

The real AIR origin and the deferred dashboard hostname were present in the
original v1 documentation and source history. They remained in later plan and
spec documents until this task replaced every tracked occurrence with
placeholders. Consequently, **publishing the current branch with its full
history would expose those historical internal hostnames**, even though the
current tree is clean.

No committed reporting key, master key, cookie, or browser session was
identified. The live reporting key used for local verification is kept in an
owner-only local file and is never committed.

## Publication options

### Option 1: fresh-history initial commit (recommended)

Create a new public repository from the current clean tree, with one initial
commit. This is the simplest way to avoid publishing historical internal
hostnames and avoids altering existing local history.

Cost: the public repository loses task-level history, review comments, and the
ability to trace each feature to its original implementation commit.

### Option 2: filtered historical history

Use a dedicated history-filtering tool to remove the origin strings from every
historical commit while preserving the task sequence.

Cost: all commit hashes and signatures change, every clone and open PR must be
recreated or rebased, and the resulting history must be verified across every
reachable ref. This is worthwhile only if preserving implementation history is
important enough to justify the operational cost.

### Option 3: accept exposure

Publish the current history unchanged.

Cost: anyone who clones the public repository can read the internal origin and
dashboard hostname from old commits. This should be chosen only after an owner
with authority over those services confirms that exposure is acceptable.

## Default fresh-history commands

Run these only after the public repository and remote URL have been chosen:

```sh
SOURCE="$HOME/path/to/task21-delivery"
PUBLIC="$HOME/path/to/enmaas-public"
PUBLIC_REMOTE='git@example.org:OWNER/REPOSITORY.git'

git init --initial-branch=main "$PUBLIC"
cd "$PUBLIC"
rsync -a \
  --exclude='.git/' \
  --exclude='.build/' \
  --exclude='dist/' \
  --exclude='.superpowers/' \
  --exclude='.vscode/' \
  "$SOURCE/" ./
git add .
git commit -m 'chore: initial public release'
git remote add origin "$PUBLIC_REMOTE"
git push -u origin main
```

Before pushing, verify the fresh tree again:

```sh
git grep -I -n -i -E '(credential|secret|cookie|origin|dashboard)'
swift test
```

The first command is a manual review aid: inspect the report and classify every
hit. It is not a substitute for the owner’s security review.

## Post-publication checklist

1. Create the GitHub repository and configure branch and tag protection.
2. Push the fresh initial commit and verify hosted CI on all four runners.
3. Create the separate Homebrew tap repository using the packaging templates.
4. Tag an RC and run the hosted release rehearsal.
5. Verify the draft asset manifest and checksums.
6. Publish a stable tag and run `scripts/tap-bump.sh`.
7. On a clean macOS machine, install from the tap and complete the Gatekeeper
   workaround.
8. On clean Ubuntu x64 and arm64 machines or containers, install both `.deb`
   files and run the package verification.
9. Repeat the tracked-file and history audit on the public repository.
