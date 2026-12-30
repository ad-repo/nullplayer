#!/bin/bash
# Create or update a GitHub release with human-friendly download assets.
#
# Usage: ./scripts/create_release.sh [--skip-build] [--draft] [--prerelease] [--dry-run] [--replace-versioned] [--skip-tap]
#
# Builds both DMG pairs (Apple Silicon and experimental Intel), checks the Homebrew cask layout before
# building when this run could update the tap (not with --skip-tap, --draft or --prerelease), then uploads.
# --dry-run builds, prints the release notes and exits: it uploads nothing and edits nothing; the cask
# layout check is read-only and still runs when the tap would be updated.

set -eo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

log_info() { echo -e "${BLUE}ℹ${NC} $1"; }
log_success() { echo -e "${GREEN}✓${NC} $1"; }
log_warning() { echo -e "${YELLOW}⚠${NC} $1"; }
log_error() { echo -e "${RED}✗${NC} $1" >&2; }

cd "$(dirname "$0")/.."
REPO_ROOT=$(pwd)

INFO_PLIST="$REPO_ROOT/Sources/NullPlayer/Resources/Info.plist"
RELEASE_TEMPLATE="$REPO_ROOT/.github/release_template.md"
CHANGELOG="$REPO_ROOT/CHANGELOG.md"
DIST_DIR="$REPO_ROOT/dist"

# Homebrew tap (a separate repo, not cloned locally — edited via the GitHub API).
TAP_REPO="ad-repo/homebrew-nullplayer"
CASK_PATH="Casks/nullplayer.rb"

VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$INFO_PLIST")
TAG="$VERSION"
# Apple Silicon keeps the original asset names; the Intel build is NullPlayer-Intel.dmg (experimental)
VERSIONED_DMG="$DIST_DIR/NullPlayer-$VERSION.dmg"
STABLE_DMG="$DIST_DIR/NullPlayer.dmg"
VERSIONED_DMG_INTEL="$DIST_DIR/NullPlayer-$VERSION-Intel.dmg"
STABLE_DMG_INTEL="$DIST_DIR/NullPlayer-Intel.dmg"
NOTES_FILE=$(mktemp "${TMPDIR:-/tmp}/nullplayer-release-$VERSION.XXXXXX")
CHANGELOG_FILE=$(mktemp "${TMPDIR:-/tmp}/nullplayer-changelog-$VERSION.XXXXXX")

SKIP_BUILD=false
DRY_RUN=false
REPLACE_VERSIONED=false
SKIP_TAP=false
DRAFT_OR_PRERELEASE=false
VERSIONED_PUBLISHED=false
RELEASE_FLAGS=()
RELEASE_TARGET=""

cleanup() {
    rm -f "$NOTES_FILE" "$CHANGELOG_FILE"
}
trap cleanup EXIT

for arg in "$@"; do
    case "$arg" in
        --skip-build)
            SKIP_BUILD=true
            ;;
        --draft)
            RELEASE_FLAGS+=(--draft)
            DRAFT_OR_PRERELEASE=true
            ;;
        --prerelease)
            RELEASE_FLAGS+=(--prerelease)
            DRAFT_OR_PRERELEASE=true
            ;;
        --dry-run)
            DRY_RUN=true
            ;;
        --replace-versioned)
            REPLACE_VERSIONED=true
            ;;
        --skip-tap)
            SKIP_TAP=true
            ;;
        *)
            log_error "Unknown argument: $arg"
            exit 1
            ;;
    esac
done

require_release_source() {
    local current_branch local_head remote_main remote_tag_sha status_output

    if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        log_error "Release must be run from the NullPlayer git checkout"
        exit 1
    fi

    current_branch=$(git branch --show-current)
    if [[ "$current_branch" != "main" ]]; then
        log_error "Release must be run from main, not '$current_branch'"
        log_error "Run: git switch main && git pull --ff-only origin main"
        exit 1
    fi

    status_output=$(git status --porcelain)
    if [[ -n "$status_output" ]]; then
        log_error "Release checkout has uncommitted changes"
        log_error "Commit or stash them, then run from a clean main checkout"
        exit 1
    fi

    log_info "Checking origin/main"
    git fetch --quiet origin main:refs/remotes/origin/main

    local_head=$(git rev-parse HEAD)
    remote_main=$(git rev-parse origin/main)
    if [[ "$local_head" != "$remote_main" ]]; then
        log_error "Local main is not up to date with origin/main"
        log_error "Run: git pull --ff-only origin main"
        exit 1
    fi

    remote_tag_sha=$(git ls-remote origin "refs/tags/$TAG^{}" | awk '{print $1}' | head -n 1)
    if [[ -z "$remote_tag_sha" ]]; then
        remote_tag_sha=$(git ls-remote origin "refs/tags/$TAG" | awk '{print $1}' | head -n 1)
    fi
    if [[ -n "$remote_tag_sha" && "$remote_tag_sha" != "$local_head" ]]; then
        log_error "Remote tag $TAG already points at $remote_tag_sha, not current main $local_head"
        log_error "Refusing to publish assets that would not match the release tag"
        exit 1
    fi

    RELEASE_TARGET="$local_head"
    log_info "Release source: main@$RELEASE_TARGET"
}

# Read the cask from the tap, read-only, in one API response: its blob sha and its content.
# Sets CASK_BLOB_SHA and CASK_OLD_CONTENT. Fails when the cask is not in the per-architecture layout,
# so a run that would update the tap stops before it builds or publishes anything.
fetch_homebrew_cask() {
    local cask_meta content_b64

    # Fetch the blob sha and content from one API response. Two separate calls
    # could race a concurrent edit to the tap and PUT a newer sha with older
    # content, silently clobbering the intervening change. gsub flattens the
    # base64 (GitHub wraps it in newlines) so it reads back as a single line.
    if ! cask_meta=$(gh api "repos/$TAP_REPO/contents/$CASK_PATH" --jq '.sha, (.content | gsub("\n"; ""))'); then
        log_error "Could not read $CASK_PATH from $TAP_REPO; update the cask manually"
        return 1
    fi
    CASK_BLOB_SHA=${cask_meta%%$'\n'*}
    content_b64=${cask_meta#*$'\n'}
    CASK_OLD_CONTENT=$(base64 -d <<<"$content_b64")

    if ! grep -Eq '^[[:space:]]*sha256 arm: "' <<<"$CASK_OLD_CONTENT"; then
        log_error "$CASK_PATH in $TAP_REPO is not in the per-architecture layout (sha256 arm: ..., intel: ...)"
        log_error "Convert the cask to the per-architecture layout first (see docs/development-workflow.md)"
        return 1
    fi
}

# True when this run could point the tap at a new version. The tap step below also needs both versioned
# assets uploaded by this run (VERSIONED_PUBLISHED), which is only known after the upload.
tap_update_possible() {
    [[ "$SKIP_TAP" != true && "$DRAFT_OR_PRERELEASE" != true ]]
}

if [[ ! -f "$RELEASE_TEMPLATE" ]]; then
    log_error "Missing release template: $RELEASE_TEMPLATE"
    exit 1
fi

require_release_source

# Check the tap's cask layout before anything is built or published, read-only, whenever this run
# could update the tap. update_homebrew_tap checks again when it writes.
if tap_update_possible; then
    log_info "Checking $CASK_PATH layout in $TAP_REPO (read-only)"
    if ! fetch_homebrew_cask; then
        log_error "Nothing was built or published"
        exit 1
    fi
    log_success "Homebrew cask is in the per-architecture layout"
fi

if [[ "$SKIP_BUILD" == true ]]; then
    log_info "Using existing DMG build"
    if [[ ! -f "$VERSIONED_DMG" ]]; then
        log_error "Missing versioned DMG: $VERSIONED_DMG"
        exit 1
    fi
    if [[ ! -f "$VERSIONED_DMG_INTEL" ]]; then
        log_error "Missing versioned Intel DMG: $VERSIONED_DMG_INTEL"
        exit 1
    fi
    cp "$VERSIONED_DMG" "$STABLE_DMG"
    cp "$VERSIONED_DMG_INTEL" "$STABLE_DMG_INTEL"
else
    log_info "Building release DMGs (Apple Silicon, then Intel)"
    ./scripts/build_dmg.sh
    ./scripts/build_dmg.sh --arch x86_64
fi

if [[ ! -f "$VERSIONED_DMG" || ! -f "$STABLE_DMG" || ! -f "$VERSIONED_DMG_INTEL" || ! -f "$STABLE_DMG_INTEL" ]]; then
    log_error "Expected release assets were not created"
    exit 1
fi

# The download docs promise a Developer ID signed, notarized DMG; refuse to ship anything else.
for dmg in "$VERSIONED_DMG" "$VERSIONED_DMG_INTEL"; do
    if ! xcrun stapler validate -q "$dmg" \
        || ! spctl --assess --type open --context context:primary-signature "$dmg"; then
        log_error "DMG is not Developer ID signed and notarized: $dmg"
        log_error "Build with DEVELOPER_ID and NOTARY_PROFILE set"
        exit 1
    fi
done

awk -v version="$VERSION" '
    $0 == "## " version { found = 1; next }
    found && /^## / { exit }
    found { print }
' "$CHANGELOG" | sed '/./,$!d' > "$CHANGELOG_FILE"

if [[ ! -s "$CHANGELOG_FILE" ]]; then
    log_warning "No CHANGELOG.md section found for $VERSION; release notes will use a placeholder"
    echo "- Release notes pending." > "$CHANGELOG_FILE"
fi

awk -v changelog_file="$CHANGELOG_FILE" '
    $0 == "{{CHANGELOG}}" {
        while ((getline line < changelog_file) > 0) {
            print line
        }
        close(changelog_file)
        next
    }
    { print }
' "$RELEASE_TEMPLATE" | sed "s|{{TAG}}|$TAG|g" > "$NOTES_FILE"

log_info "Release tag: $TAG"
log_info "Versioned asset: $VERSIONED_DMG"
log_info "Stable asset: $STABLE_DMG"
log_info "Versioned Intel asset: $VERSIONED_DMG_INTEL"
log_info "Stable Intel asset: $STABLE_DMG_INTEL"
log_info "Release notes: $NOTES_FILE"

if [[ "$DRY_RUN" == true ]]; then
    log_info "Dry run requested; no uploads and no tap edits"
    echo ""
    cat "$NOTES_FILE"
    exit 0
fi

if ! command -v gh >/dev/null 2>&1; then
    log_error "GitHub CLI not found. Install gh or create the release manually."
    exit 1
fi

release_asset_exists() {
    local tag="$1"
    local asset_name="$2"

    gh release view "$tag" --json assets --jq '.assets[].name' | grep -Fxq "$asset_name"
}

if gh release view "$TAG" >/dev/null 2>&1; then
    log_info "Updating existing GitHub release $TAG"
    gh release edit "$TAG" --title "$VERSION" --notes-file "$NOTES_FILE" "${RELEASE_FLAGS[@]}"

    gh release upload "$TAG" "$STABLE_DMG#Download for macOS" "$STABLE_DMG_INTEL#Download for macOS (Intel, experimental)" --clobber

    if [[ "$REPLACE_VERSIONED" == true ]]; then
        log_warning "Replacing versioned release assets; the Homebrew cask SHA256 values may change"
        gh release upload "$TAG" "$VERSIONED_DMG#Versioned archive / Homebrew" \
            "$VERSIONED_DMG_INTEL#Versioned archive / Homebrew (Intel, experimental)" --clobber
        VERSIONED_PUBLISHED=true
    elif release_asset_exists "$TAG" "NullPlayer-$VERSION.dmg" && release_asset_exists "$TAG" "NullPlayer-$VERSION-Intel.dmg"; then
        log_info "Versioned assets already exist; leaving them unchanged"
    else
        # Upload only what is missing, so an existing asset keeps its checksum. A local rebuild does not
        # match a kept asset's checksum, so the cask is only pointed at this run's files when both were uploaded.
        arm_present=false
        intel_present=false
        if release_asset_exists "$TAG" "NullPlayer-$VERSION.dmg"; then
            arm_present=true
        else
            gh release upload "$TAG" "$VERSIONED_DMG#Versioned archive / Homebrew"
        fi
        if release_asset_exists "$TAG" "NullPlayer-$VERSION-Intel.dmg"; then
            intel_present=true
        else
            gh release upload "$TAG" "$VERSIONED_DMG_INTEL#Versioned archive / Homebrew (Intel, experimental)"
        fi
        if [[ "$arm_present" == false && "$intel_present" == false ]]; then
            VERSIONED_PUBLISHED=true
        else
            log_warning "Only part of the versioned set was already on the release; leaving the Homebrew cask as-is"
            log_warning "Update the cask by hand with the published sha256 values, or re-run with --replace-versioned"
        fi
    fi
else
    log_info "Creating GitHub release $TAG"
    gh release create "$TAG" \
        "$STABLE_DMG#Download for macOS" \
        "$VERSIONED_DMG#Versioned archive / Homebrew" \
        "$STABLE_DMG_INTEL#Download for macOS (Intel, experimental)" \
        "$VERSIONED_DMG_INTEL#Versioned archive / Homebrew (Intel, experimental)" \
        --title "$VERSION" \
        --target "$RELEASE_TARGET" \
        --notes-file "$NOTES_FILE" \
        "${RELEASE_FLAGS[@]}"
    VERSIONED_PUBLISHED=true
fi

log_success "Release $TAG is ready"

# Point the Homebrew tap at the versioned DMG we just published. Only run when
# the versioned asset actually changed (a full release, a fresh upload, or an
# explicit --replace-versioned) so brew users on an untouched asset aren't
# disturbed, and never for drafts/prereleases whose download URL isn't live yet.
update_homebrew_tap() {
    local sha sha_intel new_content commit_url cask_file

    log_info "Updating Homebrew cask $CASK_PATH in $TAP_REPO"

    sha=$(shasum -a 256 "$VERSIONED_DMG" | awk '{print $1}')
    sha_intel=$(shasum -a 256 "$VERSIONED_DMG_INTEL" | awk '{print $1}')

    if ! fetch_homebrew_cask; then
        return 1
    fi

    cask_file=$(mktemp "${TMPDIR:-/tmp}/nullplayer-cask-$VERSION.XXXXXX")
    printf '%s\n' "$CASK_OLD_CONTENT" > "$cask_file"

    # Only version and the per-architecture sha256 line change; the cask url is templated on #{version}
    # and #{arch}. A cask that slipped past the layout check has no match, so nothing is written.
    sed -i '' -E "s/version \"[^\"]*\"/version \"$VERSION\"/" "$cask_file"
    sed -i '' -E "s/^([[:space:]]*)sha256 arm: \"[^\"]*\", intel: \"[^\"]*\"/\1sha256 arm: \"$sha\", intel: \"$sha_intel\"/" "$cask_file"

    if ! grep -q "version \"$VERSION\"" "$cask_file" \
        || ! grep -q "sha256 arm: \"$sha\", intel: \"$sha_intel\"" "$cask_file"; then
        log_error "Could not rewrite version or the per-architecture sha256 in $CASK_PATH; leaving the tap untouched"
        rm -f "$cask_file"
        return 1
    fi

    new_content=$(cat "$cask_file")
    if [[ "$new_content" == "$CASK_OLD_CONTENT" ]]; then
        log_info "Homebrew cask already at $VERSION with matching sha256 values; nothing to update"
        rm -f "$cask_file"
        return 0
    fi

    commit_url=$(gh api -X PUT "repos/$TAP_REPO/contents/$CASK_PATH" \
        -f message="Update NullPlayer to $VERSION" \
        -f content="$(base64 -i "$cask_file")" \
        -f sha="$CASK_BLOB_SHA" -q '.commit.html_url')

    rm -f "$cask_file"
    log_success "Homebrew cask updated: $commit_url"
    log_info "brew upgrade --cask ad-repo/nullplayer/nullplayer now pulls $VERSION"
}

if [[ "$SKIP_TAP" == true ]]; then
    log_info "Skipping Homebrew tap update (--skip-tap)"
elif [[ "$DRAFT_OR_PRERELEASE" == true ]]; then
    log_info "Draft/prerelease build; leaving the Homebrew cask on the current release"
elif [[ "$VERSIONED_PUBLISHED" != true ]]; then
    log_info "Versioned asset unchanged; leaving the Homebrew cask as-is"
else
    update_homebrew_tap
fi
