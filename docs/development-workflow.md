# Development Workflow

## Running the App

```bash
./scripts/bootstrap.sh      # Download frameworks (first time only)
./scripts/fetch_oracle_data.sh # Oracle captures for AIMP/Sonique skin comparisons (optional, private repo access)
./scripts/kill_build_run.sh # Kill, build (release), and launch
```

The `kill_build_run.sh` script:
1. Kills any running NullPlayer instances (`pkill -9 -x NullPlayer`)
2. Builds in release mode (`swift build -c release`, with `--build-system native` when the
   toolchain offers it — see below)
3. Launches in background the binary SwiftPM reports via `--show-bin-path`
   (`.build/arm64-apple-macosx/release/NullPlayer &`)

**Build system.** Swift 6.4 made `swiftbuild` SwiftPM's default. It writes products to
`.build/out/Products/<Config>/` and lays out resource bundles differently (`Contents/Resources/`).
`scripts/lib/swiftpm.sh` pins the native build system wherever `swift build --help` lists it, and
passes no flag on older toolchains (which build natively by default); `kill_build_run.sh`,
`build_dmg.sh`, `build_mas.sh` and the render sweeps all source it. A plain `swift test` works under
either build system. A plain `swift build` on 6.4 builds into `.build/out/` and leaves the binary the
scripts run untouched; pass `--build-system native` to rebuild that one by hand.

Release mode is intentional — it matches the DMG distribution binary and catches optimization-related issues early. The script exits immediately after launch; the app continues independently.

```bash
pgrep -l NullPlayer  # Check if app is running
```

## Monitoring Logs (Cursor IDE)

When running the build script via the Shell tool with `is_background: true`, logs are captured to a terminal file:

```text
/Users/ad/.cursor/projects/Users-ad-Projects-adamp/terminals/<shell_id>.txt
```

**To find and monitor:**

```bash
# List recent terminal files
ls -lt /Users/ad/.cursor/projects/Users-ad-Projects-adamp/terminals/*.txt | head -5

# Monitor logs continuously
tail -f /Users/ad/.cursor/projects/Users-ad-Projects-adamp/terminals/<id>.txt

# Search for specific activity
grep -i "cast\|error\|fail" /Users/ad/.cursor/projects/Users-ad-Projects-adamp/terminals/<id>.txt
```

The terminal file shows `exit_code: 0` after the build script completes, but new logs from the running app continue to appear below that marker.

## Distribution

### DMG (Direct Download)

```bash
./scripts/build_dmg.sh           # Full release build + DMG
./scripts/build_dmg.sh --skip-build  # Use existing release build
./scripts/build_dmg.sh --arch x86_64  # Experimental Intel build: dist/NullPlayer-Intel.dmg
```

Output:
- `dist/NullPlayer.app` — Application bundle
- `dist/NullPlayer-X.Y.Z.dmg` — Immutable, versioned DMG for archives, checksums, and Homebrew
- `dist/NullPlayer.dmg` — Stable-name copy for human-facing download links
- `dist/NullPlayer-X.Y.Z-Intel.dmg` and `dist/NullPlayer-Intel.dmg` — the experimental Intel build (`--arch x86_64`), built from `dist/intel/`; the Apple Silicon files are unchanged

The script builds a release binary, creates the app bundle, copies VLCKit.framework and libprojectM-4.dylib, fixes rpaths, creates the versioned DMG, and copies it to the stable `NullPlayer.dmg` filename. The final summary prints the versioned DMG's SHA256 — copy this value into the Homebrew cask on each release.

### Mac App Store

```bash
./scripts/build_mas.sh           # Full release build + signed installer package
./scripts/build_mas.sh --skip-build  # Use existing release build
```

Output:
- `dist/NullPlayer.app` — Signed application bundle
- `dist/NullPlayer-X.Y.Z.pkg` — Installer package for App Store submission

Requires environment variables (`MAS_APP_IDENTITY`, `MAS_INSTALLER_IDENTITY`, `MAS_PROVISION_PROFILE`). See `docs/mas-build-guide.md` for detailed setup and submission instructions.

## Release Flow

NullPlayer releases use the plain `X.Y.Z` tag format, matching `CFBundleShortVersionString` exactly. Do not prefix release tags with `v`.

### GitHub Release

The preferred release helper builds the DMG, creates or updates the GitHub release, and uploads both the immutable versioned asset and the stable human-friendly asset. It must be run from a clean, up-to-date `main` checkout so the DMG, release tag, and source archive all describe the same commit.

1. Bump `CFBundleShortVersionString` (and `CFBundleVersion` if needed) in `Sources/NullPlayer/Resources/Info.plist`.
2. Update `CHANGELOG.md` with a matching `## X.Y.Z` section.
3. Commit, merge to `main`, and push.
4. Pull the final release commit and run the helper from `main`:
   ```bash
   git switch main
   git pull --ff-only origin main
   ./scripts/create_release.sh
   ```

The helper fails before building if the checkout is not `main`, has uncommitted changes, is behind/ahead of `origin/main`, or if the release tag already exists on a different commit.

The helper uses `.github/release_template.md`, extracts the matching changelog section, and publishes these assets:

- `NullPlayer-X.Y.Z.dmg` — use for Homebrew and archived release references
- `NullPlayer.dmg` — use for download pages and `releases/latest/download/NullPlayer.dmg`

After publishing the release, the helper also updates the Homebrew cask (see below) so `brew upgrade` picks up the new version — no separate step is needed for a normal release.

Useful helper options:

```bash
./scripts/create_release.sh --dry-run     # Build notes and assets; reads the cask via gh api when the tap would be updated, uploads nothing
./scripts/create_release.sh --skip-build  # Reuse an existing dist/NullPlayer-X.Y.Z.dmg
./scripts/create_release.sh --draft       # Create/update the release as a draft
./scripts/create_release.sh --prerelease  # Mark the release as a prerelease
./scripts/create_release.sh --replace-versioned  # Re-upload the versioned DMG on an existing release
./scripts/create_release.sh --skip-tap    # Publish the release but do not touch the Homebrew cask
```

When updating an existing release, the helper always refreshes `NullPlayer.dmg` but leaves `NullPlayer-X.Y.Z.dmg` unchanged unless `--replace-versioned` is passed. This protects Homebrew users because the cask checksum is tied to the versioned asset.

### Homebrew Cask

NullPlayer is distributed via a personal tap at `ad-repo/homebrew-nullplayer` (`Casks/nullplayer.rb`). `create_release.sh` updates this cask automatically once the release is published: it hashes the versioned DMGs it just uploaded and edits `version` and the `sha256` line in the cask via the GitHub API (the tap is a separate repo and is **not** cloned locally). The cask `url` is templated on `#{version}` and `#{arch}` and is left untouched.

The cask must use the per-architecture layout, with one checksum for each DMG:

```ruby
cask "nullplayer" do
  arch intel: "-Intel"
  version "X.Y.Z"
  sha256 arm: "...", intel: "..."
  url "https://github.com/ad-repo/nullplayer/releases/download/#{version}/NullPlayer-#{version}#{arch}.dmg"
```

Before anything is built or published, a run that could update the tap reads the cask (read-only) and stops if it is still in the old single-checksum layout. Convert the cask first, then release. `--dry-run` runs the same read-only check, and nothing is uploaded or edited.

For the first Intel release, convert the cask by hand right before releasing: add `arch intel: "-Intel"`, put `#{arch}` in the `url`, keep the current version and Apple Silicon checksum, and use 64 zeros as the Intel checksum. Apple Silicon installs are unaffected; an Intel install fails until the release, because that version has no Intel archive. `create_release.sh` then writes both real checksums. The **Fallback** cannot do this conversion: it edits only a cask already in this layout.

The automatic update runs only when the versioned asset actually changed — a fresh release, a first upload, or an explicit `--replace-versioned` — and never for `--draft`/`--prerelease` builds, whose download URL is not live yet. Pass `--skip-tap` to publish the release without touching the cask.

To update the cask by hand (e.g. after `--skip-tap`, or if the automatic update fails), use the **Fallback** in `skills/nullplayer-release/SKILL.md`. It hashes the published versioned archives and stops before its single cask write unless both are readable and notarized. Do not take the checksums from `dist/`: after a partial retry the retained archive is an earlier upload and differs from the local rebuild.

Then verify locally:
   ```bash
   brew update
   brew install --cask ad-repo/nullplayer/nullplayer
   brew livecheck --cask ad-repo/nullplayer/nullplayer
   ```

Release DMGs are signed with a Developer ID and notarized: build with `DEVELOPER_ID` set to the signing identity and `NOTARY_PROFILE` set to a `notarytool` keychain profile. Without them `build_dmg.sh` produces an ad-hoc signed DMG that Gatekeeper blocks, so never publish one.

## Versioning

**Single source of truth:** `Sources/NullPlayer/Resources/Info.plist`

1. Edit `Info.plist`:
   - `CFBundleShortVersionString` — Marketing version (e.g., `1.1`)
   - `CFBundleVersion` — Build number (e.g., `3`)
2. Run `./scripts/build_dmg.sh`

In code: `BundleHelper.appVersion`, `BundleHelper.buildNumber`, `BundleHelper.fullVersion`

## Debugging Protocol Integrations

For complex protocol issues (Chromecast, UPnP, etc.), create standalone Swift test scripts to isolate from the full app:

```bash
swift scripts/test_chromecast.swift
```

Benefits: faster iteration, isolated environment, easier debug output. See `skills/chromecast-casting/SKILL.md` for Chromecast-specific debugging.
