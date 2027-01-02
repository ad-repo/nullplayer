---
name: nullplayer-release
description: Ship a NullPlayer release — cut a GitHub release from a built DMG and update the Homebrew tap so `brew upgrade` picks it up.
argument-hint: [version, e.g. 0.26.1]
disable-model-invocation: true
allowed-tools: Bash, Read, Edit
---

# Release Process

`./scripts/create_release.sh` is the entry point. It builds the DMG (unless `--skip-build`), extracts the release notes from `CHANGELOG.md`, creates/updates the GitHub release with both the versioned and stable DMGs, **and** updates the Homebrew cask so `brew upgrade` picks up the new version. Prefer it over running the `gh` steps by hand — the manual flow below is only a fallback for when the script fails.

Two repos are involved:

- **App repo** — `ad-repo/nullplayer` (this working copy). Holds `CHANGELOG.md`, `Info.plist`, and is where the GitHub release + DMG assets live.
- **Homebrew tap** — `ad-repo/homebrew-nullplayer` (not cloned locally; the script edits it via the GitHub API with `gh`). Holds `Casks/nullplayer.rb`.

Tags and releases are **bare** (`0.26.1`, no `v` prefix). The script tags with `CFBundleShortVersionString` verbatim.

Invoke with `/nullplayer-release <version>` (e.g. `/nullplayer-release 0.26.1`). If no version argument is given, ask the user for it — don't guess.

## Steps

### 1. Stamp the version and the changelog

First run `scripts/check_changelog.py` on an up-to-date `main`. If it lists any entry, stop and fix those
(`user-writing`) before going on: this section becomes the release notes.

The version argument is the explicit instruction to bump (it overrides [[no-version-bumps]] for this run). Set it as the marketing version and turn the `## Unreleased` changelog section into the release section:

```bash
V=0.26.1   # the version being released
git switch main && git pull --ff-only origin main
OLD=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Sources/NullPlayer/Resources/Info.plist)
# sed, not PlistBuddy Set — PlistBuddy rewrites the file and drops the NSAppTransportSecurity comment
sed -i '' "s|<string>$OLD</string>|<string>$V</string>|" Sources/NullPlayer/Resources/Info.plist
sed -i '' "s/^## Unreleased\$/## $V/" CHANGELOG.md
./scripts/generate_third_party_notices.sh  # stamps $V in ThirdPartyNotices.txt; the build does it otherwise and dirties the tree
grep -n "^## $V\$" CHANGELOG.md   # exactly one hit; if none, there was no Unreleased section — stop and ask
git diff --stat                    # Info.plist (1 line), CHANGELOG.md, ThirdPartyNotices.txt
git commit -am "Release $V" && git push origin main
```

If `## $V` already exists (a re-run), skip the `sed` — don't create a duplicate heading. Leave `CFBundleVersion` alone. Pushing to `main` is outward-facing: confirm with the user before the push.

### 2. Verify preconditions

The script derives the version from `CFBundleShortVersionString` in `Sources/NullPlayer/Resources/Info.plist` — confirm it matches the version being released.

**The helper only runs from a clean, up-to-date `main`.** Before doing anything else, `require_release_source()` hard-fails unless the checkout is on the `main` branch, has no uncommitted changes, and has `HEAD == origin/main` (it fetches `origin main` to compare); if a remote tag for the version already exists, it must already point at that same `HEAD`. The release always targets `main@HEAD` — you cannot point it at an arbitrary commit, so land the changelog/version commit on `main` and pull first.

```bash
V=0.26.1   # the version being released
git switch main && git pull --ff-only origin main  # the script requires this exact state
git status --porcelain                              # must be empty (clean tree)
/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Sources/NullPlayer/Resources/Info.plist  # must equal $V
grep -n "^## $V\$" CHANGELOG.md                    # the changelog section the notes come from must exist
gh release list -R ad-repo/nullplayer --limit 3    # confirm tag scheme + that $V isn't already released
git log --oneline -1                                # HEAD (== origin/main) is what the release tags
```

The release is cut from `main@HEAD`, which must be the commit that contains the changelog entry. If HEAD isn't that commit, get it onto `main` and pull — the script won't let you target anything else.

### 3. Run the release helper

The DMG must be Developer ID signed and notarized, or the helper refuses to publish. Neither variable is exported in the user's shell — always pass both inline, exactly as below; never ask the user for them:

```bash
export DEVELOPER_ID="Developer ID Application: Andrew Donheiser (Z5ASF6C682)"
export NOTARY_PROFILE=nullplayer   # notarytool keychain profile
./scripts/create_release.sh              # build DMG, publish release, update the Homebrew cask
./scripts/create_release.sh --skip-build # reuse an existing dist/NullPlayer-$V.dmg instead of rebuilding
```

The helper prints the versioned/stable asset paths, the SHA256, and — after publishing — the Homebrew cask commit URL. It:

- extracts the `## $V` section from `CHANGELOG.md` (falling back to a placeholder with a warning if missing) and merges it into `.github/release_template.md`,
- builds the Intel DMG too (`build_dmg.sh --arch x86_64`), and uploads `NullPlayer-$V-Intel.dmg` and `NullPlayer-Intel.dmg` beside the Apple Silicon pair. The Intel build is experimental until `tasks/MISC_TASKS.md` M201 closes, and the release notes and download page say so.
- uploads `NullPlayer-$V.dmg` (versioned, what Homebrew pins to) and `NullPlayer.dmg` (stable, `releases/latest/download`),
- hashes the versioned DMG and rewrites `version` + `sha256` in `Casks/nullplayer.rb` via the GitHub API.

Useful flags: `--dry-run` (build notes/assets, don't call GitHub), `--draft` / `--prerelease` (the cask is left alone for these), `--replace-versioned` (re-upload the versioned DMG on an existing release, refreshing the cask sha), `--skip-tap` (publish without touching the cask).

The cask update runs automatically only when the versioned asset actually changed (a fresh release, a first upload, or `--replace-versioned`) and never for drafts/prereleases whose download URL isn't live yet.

### 4. Verify the release is live and downloadable (deterministic)

Run this **after** the helper reports success. It is deterministic: every check is an exact assertion (published state, asset names, HTTP 200, byte-for-byte sha256, cask contents, `brew fetch` checksum), it prints `PASS`/`FAIL` per line, and it exits non-zero if anything fails — so it is safe to gate a release on. The stable downloads must match the local DMG this run uploaded; each versioned download must match the cask's pinned sha256 (the published bytes Homebrew pins, which after a partial retry can differ from a local rebuild).

```bash
V=0.26.1                       # the released version
REPO=ad-repo/nullplayer        # app repo AND the cask tap shorthand
TAP=ad-repo/homebrew-nullplayer
LOCAL_DMG="dist/NullPlayer-$V.dmg"

fail=0
note() { [[ $1 == 0 ]] && printf 'PASS %s\n' "$2" || { printf 'FAIL %s\n' "$2"; fail=1; }; }

LOCAL_DMG_INTEL="dist/NullPlayer-$V-Intel.dmg"
[[ -f "$LOCAL_DMG" ]] || { echo "FAIL missing $LOCAL_DMG (build or --skip-build first)"; exit 1; }
[[ -f "$LOCAL_DMG_INTEL" ]] || { echo "FAIL missing $LOCAL_DMG_INTEL (build or --skip-build first)"; exit 1; }
EXPECTED=$(shasum -a 256 "$LOCAL_DMG" | awk '{print $1}')
EXPECTED_INTEL=$(shasum -a 256 "$LOCAL_DMG_INTEL" | awk '{print $1}')

# --- GitHub release: both architectures ---
[[ "$(gh release view "$V" -R "$REPO" --json isDraft -q .isDraft)" == false ]]
note $? "release $V is published (not a draft)"

assets=$(gh release view "$V" -R "$REPO" --json assets -q '.assets[].name')
for asset in "NullPlayer-$V.dmg" "NullPlayer.dmg" "NullPlayer-$V-Intel.dmg" "NullPlayer-Intel.dmg"; do
    grep -qx "$asset" <<<"$assets"; note $? "asset $asset attached"
done

check_download() { # $1 = URL, $2 = expected sha256 of that asset
    local tmp code got
    tmp=$(mktemp)
    code=$(curl -sL -w '%{http_code}' -o "$tmp" "$1")
    got=$(shasum -a 256 "$tmp" | awk '{print $1}')
    rm -f "$tmp"
    [[ "$code" == 200 && "$got" == "$2" ]]
    note $? "HTTP 200 + sha256 matches: $1"
}
check_download "https://github.com/$REPO/releases/latest/download/NullPlayer.dmg" "$EXPECTED"
check_download "https://github.com/$REPO/releases/latest/download/NullPlayer-Intel.dmg" "$EXPECTED_INTEL"

# --- Homebrew cask: the per-architecture layout pins both checksums ---
# Each versioned archive must match the cask's pin, not the local build: after a partial retry the
# retained archive is an earlier upload and differs from dist/.
CASK_CHECK=$(mktemp)
gh api "repos/$TAP/contents/Casks/nullplayer.rb" -q .content | base64 -d > "$CASK_CHECK"
grep -q "version \"$V\"" "$CASK_CHECK"; note $? "cask pins version $V"
read -r PIN_ARM PIN_INTEL < <(sed -n -E 's/^[[:space:]]*sha256 arm: "([0-9a-f]{64})", intel: "([0-9a-f]{64})".*/\1 \2/p' "$CASK_CHECK")
rm -f "$CASK_CHECK"
[[ -n "$PIN_ARM" && -n "$PIN_INTEL" ]]; note $? "cask pins a sha256 for each architecture"
check_download "https://github.com/$REPO/releases/download/$V/NullPlayer-$V.dmg" "$PIN_ARM"
check_download "https://github.com/$REPO/releases/download/$V/NullPlayer-$V-Intel.dmg" "$PIN_INTEL"

brew tap "$REPO" >/dev/null 2>&1
brew update >/dev/null 2>&1
brew fetch --cask --arch=arm "$REPO/nullplayer" --force >/dev/null 2>&1
note $? "brew fetch (arm) downloads and checksum-verifies the cask artifact"
brew fetch --cask --arch=intel "$REPO/nullplayer" --force >/dev/null 2>&1
note $? "brew fetch (intel) downloads and checksum-verifies the cask artifact"

if [[ $fail == 0 ]]; then echo "ALL CHECKS PASSED"; else echo "SOME CHECKS FAILED"; exit 1; fi
```

`brew fetch` (rather than `brew install`) verifies the cask URL is live and its `sha256` matches the actual download **without** mutating the machine's installed apps — a non-zero exit means either the URL is wrong or the checksum drifted. If any line reports `FAIL`, do not announce the release; fix the failing asset/cask first (usually a stale `--replace-versioned` sha, a cask whose arm or intel checksum is stale, or a draft that was never published).

### 5. Report

Give the user the release URL (`gh release view "$V" -R ad-repo/nullplayer --json url -q .url`) and the cask commit URL the script printed, confirm the verification block above printed `ALL CHECKS PASSED`, and note that `brew upgrade --cask ad-repo/nullplayer/nullplayer` now pulls the new version.

## Fallback: update the Homebrew cask by hand

Only if `create_release.sh` published the release but the cask step failed (or you ran `--skip-tap`). The cask pins `version` and one `sha256` per architecture (`sha256 arm: "...", intel: "..."`). Pin the **published versioned archives**, the bytes Homebrew downloads, not `dist/`: after a partial retry the retained archive is an earlier upload and differs from a local rebuild. Hash both, stop unless both are readable and notarized, then edit `Casks/nullplayer.rb` via the API with a single PUT — the tap isn't cloned locally. Set `V` first, as in step 2:

```bash
V=0.26.1
published_sha() { # $1 = versioned asset name; prints the published archive's sha256, fails unless it is notarized
  local tmp sha
  tmp=$(mktemp -d)/$1   # stapler needs the .dmg name
  curl -sfL -o "$tmp" "https://github.com/ad-repo/nullplayer/releases/download/$V/$1" || { rm -f "$tmp"; return 1; }
  xcrun stapler validate -q "$tmp" >&2 && spctl --assess --type open --context context:primary-signature "$tmp" \
    || { rm -f "$tmp"; return 1; }
  sha=$(shasum -a 256 "$tmp") || sha=""   # the pipeline's status would be awk's, not shasum's
  rm -f "$tmp"
  sha=${sha%% *}
  [[ $sha =~ ^[0-9a-f]{64}$ ]] || return 1
  printf '%s' "$sha"
}
SHA=$(published_sha "NullPlayer-$V.dmg") && SHA_INTEL=$(published_sha "NullPlayer-$V-Intel.dmg") \
  || { echo "FAIL a published versioned archive is missing or not notarized; nothing committed"; exit 1; }
echo "published arm sha256:   $SHA"
echo "published intel sha256: $SHA_INTEL"

# Fetch the cask + its blob sha (needed to commit an update)
CASK_TMP=$(mktemp)
gh api repos/ad-repo/homebrew-nullplayer/contents/Casks/nullplayer.rb -q .content | base64 -d > "$CASK_TMP"
BLOBSHA=$(gh api repos/ad-repo/homebrew-nullplayer/contents/Casks/nullplayer.rb -q .sha)

# Replace the version and both sha256 values in the per-architecture line (no old values needed)
sed -i '' -E "s/version \"[^\"]*\"/version \"$V\"/" "$CASK_TMP"
sed -i '' -E "s/^([[:space:]]*)sha256 arm: \"[^\"]*\", intel: \"[^\"]*\"/\1sha256 arm: \"$SHA\", intel: \"$SHA_INTEL\"/" "$CASK_TMP"

# Stop before the PUT unless both edits landed (a non-matching sed writes nothing)
grep -q "version \"$V\"" "$CASK_TMP" \
  && grep -q "sha256 arm: \"$SHA\", intel: \"$SHA_INTEL\"" "$CASK_TMP" \
  || { echo "FAIL cask edit did not match; nothing committed"; rm -f "$CASK_TMP"; exit 1; }
grep -E 'version |sha256 ' "$CASK_TMP"          # sanity check: version and both checksums changed

# Commit the update
gh api -X PUT repos/ad-repo/homebrew-nullplayer/contents/Casks/nullplayer.rb \
  -f message="Update NullPlayer to $V" \
  -f content="$(base64 -i "$CASK_TMP")" \
  -f sha="$BLOBSHA" -q '.commit.html_url'
rm -f "$CASK_TMP"
```

Only `version` and the two `sha256` values change. The `url` line is templated on `#{version}` and `#{arch}` and needs no edit. Leave `zap` and the keychain note alone.

## Gotchas

- **Replacing an asset resets its download count.** GitHub counts per upload, and re-running the helper on an existing release replaces the stable DMGs (`--replace-versioned` replaces the versioned ones too). Note the old counts first (`gh release view "$V" -R ad-repo/nullplayer --json assets -q '.assets[] | "\(.name) \(.downloadCount)"'`) and add them to `DELETED` in `ad-repo/nullplayer-www`'s `release.js` and `_data/release.js`.
- **sha256 must match the published versioned archive byte-for-byte.** Homebrew downloads the versioned asset, so the cask pins its bytes. After a partial retry the retained archive can differ from `dist/`; a cask pinned to a local rebuild fails with a checksum mismatch.
- **Tag scheme is bare** (no `v`). The script tags with `CFBundleShortVersionString`; `gh release list` is the source of truth. Older tags used `v` prefixes, don't copy those.
- **The tap is a separate repo** with its own commit history — the cask change does NOT go in the app repo, and the script edits it via `gh api`, not by committing to this working copy.
- **GitHub blob `sha`** in the PUT call is the existing file's blob sha (from the GET), not the DMG hash — they're unrelated. Omitting it on an update fails.
