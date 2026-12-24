#!/bin/bash
# NullPlayer App Bundle Assembly Helper
# Shared by build_dmg.sh and build_mas.sh
# Expects: REPO_ROOT, BUILD_DIR, SKIP_BUILD set by caller, and scripts/lib/swiftpm.sh sourced
#          (SWIFTPM_ARGS; BUILD_DIR from swiftpm_bin_path release)
# Expects: log_info, log_success, log_warning, log_error functions defined by caller

assemble_app() {
    local APP_BUNDLE="$1"

    # Derive subdirectories from the bundle path
    local CONTENTS_DIR="$APP_BUNDLE/Contents"
    local MACOS_DIR="$CONTENTS_DIR/MacOS"
    local FRAMEWORKS_DIR="$CONTENTS_DIR/Frameworks"
    local RESOURCES_DIR="$CONTENTS_DIR/Resources"

    # Step 1: Check frameworks exist
    log_info "Checking required frameworks..."
    if [[ ! -d "$REPO_ROOT/Frameworks/VLCKit.framework" ]] || [[ ! -f "$REPO_ROOT/Frameworks/libprojectM-4.dylib" ]]; then
        log_error "Required frameworks not found. Run ./scripts/bootstrap.sh first."
        exit 1
    fi
    log_success "Frameworks found"

    # Step 2: Build release binary
    if [[ "$SKIP_BUILD" == false ]]; then
        log_info "Building release binary..."
        swift build -c release ${SWIFTPM_ARGS[@]+"${SWIFTPM_ARGS[@]}"}
        log_success "Build complete"
    else
        log_info "Skipping build (--skip-build)"
        if [[ ! -f "$BUILD_DIR/NullPlayer" ]]; then
            log_error "No release build found at $BUILD_DIR/NullPlayer"
            exit 1
        fi
    fi

    # Step 3: Clean and create app bundle structure
    log_info "Creating app bundle structure..."
    rm -rf "$APP_BUNDLE"
    mkdir -p "$MACOS_DIR"
    mkdir -p "$FRAMEWORKS_DIR"
    mkdir -p "$RESOURCES_DIR"

    # Step 4: Copy executable and write PkgInfo
    log_info "Copying executable..."
    cp "$BUILD_DIR/NullPlayer" "$MACOS_DIR/"
    printf 'APPL????' > "$CONTENTS_DIR/PkgInfo"

    # Step 5: Copy frameworks
    log_info "Copying frameworks..."
    cp -R "$REPO_ROOT/Frameworks/VLCKit.framework" "$FRAMEWORKS_DIR/"
    cp "$REPO_ROOT/Frameworks/libprojectM-4.dylib" "$FRAMEWORKS_DIR/"
    ln -sf "libprojectM-4.dylib" "$FRAMEWORKS_DIR/libprojectM-4.4.dylib"

    # Copy ogg and vorbis frameworks from xcframework artifacts
    OGG_FRAMEWORK="$REPO_ROOT/.build/artifacts/ogg-binary-xcframework/ogg/ogg.xcframework/macos-arm64_x86_64/ogg.framework"
    VORBIS_FRAMEWORK="$REPO_ROOT/.build/artifacts/vorbis-binary-xcframework/vorbis/vorbis.xcframework/macos-arm64_x86_64/vorbis.framework"

    if [[ -d "$OGG_FRAMEWORK" ]]; then
        cp -R "$OGG_FRAMEWORK" "$FRAMEWORKS_DIR/"
    else
        log_warning "ogg.framework not found - app may not run"
    fi

    if [[ -d "$VORBIS_FRAMEWORK" ]]; then
        cp -R "$VORBIS_FRAMEWORK" "$FRAMEWORKS_DIR/"
    else
        log_warning "vorbis.framework not found - app may not run"
    fi

    # Step 5b: Thin the bundled binaries to the executable's architectures.
    thin_bundled_binaries "$MACOS_DIR" "$FRAMEWORKS_DIR"

    # Step 6: Copy resources from the build output
    log_info "Copying resources..."
    # The swift build puts resources in NullPlayer_NullPlayer.bundle/Resources
    BUNDLE_RESOURCES="$BUILD_DIR/NullPlayer_NullPlayer.bundle/Resources"
    if [[ -d "$BUNDLE_RESOURCES" ]]; then
        cp -R "$BUNDLE_RESOURCES/"* "$RESOURCES_DIR/" 2>/dev/null || true
        log_success "Resources copied (Presets, Textures, etc.)"
    else
        log_warning "No resources found at $BUNDLE_RESOURCES"
    fi

    # Copy ALL Metal shader files from bundle root (SPM places .copy() files there)
    # Includes: SpectrumShaders, FlameShaders, CosmicShaders, ElectricityShaders, MatrixShaders, BloomShader
    for metal_file in "$BUILD_DIR/NullPlayer_NullPlayer.bundle/"*.metal; do
        if [[ -f "$metal_file" ]]; then
            cp "$metal_file" "$RESOURCES_DIR/"
        fi
    done
    log_success "Metal shaders copied"

    # Also copy Info.plist from source
    cp "$REPO_ROOT/Sources/NullPlayer/Resources/Info.plist" "$CONTENTS_DIR/"

    # Step 6a: Refresh the aggregated third-party notices so they match the
    # current Info.plist version. The notices file embeds the app version on its
    # second line, so a version bump leaves the committed copy stale and trips the
    # Step 6b validation below. Regenerate the committed source (so git stays
    # current — commit the result) and refresh the bundle's copy directly so the
    # build self-heals even under --skip-build (where the SPM-copied resource
    # above is from a previous build).
    log_info "Refreshing third-party notices..."
    SRC_NOTICES="$REPO_ROOT/Sources/NullPlayer/Resources/ThirdPartyLicenses/ThirdPartyNotices.txt"
    "$REPO_ROOT/scripts/generate_third_party_notices.sh" --output "$SRC_NOTICES" >/dev/null
    mkdir -p "$RESOURCES_DIR/ThirdPartyLicenses"
    cp "$SRC_NOTICES" "$RESOURCES_DIR/ThirdPartyLicenses/ThirdPartyNotices.txt"
    log_success "Third-party notices refreshed"

    # Step 6b: Validate third-party notices for every bundled dependency.
    # Forward: every component in scripts/third_party_components.tsv ships its
    # license text. Reverse: every framework/dylib in Contents/Frameworks is
    # covered by a manifest entry. Fails the build on any gap.
    log_info "Validating bundled third-party notices..."
    "$REPO_ROOT/scripts/validate_notices.sh" "$RESOURCES_DIR" "$FRAMEWORKS_DIR"

    # Step 7: Create app icon from AppIcon.png
    APP_ICON_PNG="$REPO_ROOT/Sources/NullPlayer/Resources/AppIcon.png"
    if [[ -f "$APP_ICON_PNG" ]]; then
        log_info "Creating app icon..."
        ICONSET_DIR="$REPO_ROOT/dist/AppIcon.iconset"
        rm -rf "$ICONSET_DIR"
        mkdir -p "$ICONSET_DIR"

        # AppIcon.png is finished 1024px macOS artwork (its own squircle, shadow
        # and transparent padding), so each size is a plain downscale — no trim
        # or mask, which would cut into the artwork's shape.
        resize_icon() {
            magick "$APP_ICON_PNG" -resize "$1x$1" "PNG32:$2"
        }

        # Generate all required icon sizes
        resize_icon 16   "$ICONSET_DIR/icon_16x16.png"
        resize_icon 32   "$ICONSET_DIR/icon_16x16@2x.png"
        resize_icon 32   "$ICONSET_DIR/icon_32x32.png"
        resize_icon 64   "$ICONSET_DIR/icon_32x32@2x.png"
        resize_icon 128  "$ICONSET_DIR/icon_128x128.png"
        resize_icon 256  "$ICONSET_DIR/icon_128x128@2x.png"
        resize_icon 256  "$ICONSET_DIR/icon_256x256.png"
        resize_icon 512  "$ICONSET_DIR/icon_256x256@2x.png"
        resize_icon 512  "$ICONSET_DIR/icon_512x512.png"
        resize_icon 1024 "$ICONSET_DIR/icon_512x512@2x.png"

        # Create .icns file
        iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES_DIR/AppIcon.icns"
        rm -rf "$ICONSET_DIR"
        log_success "App icon created"
    else
        log_warning "AppIcon.png not found, skipping icon creation"
    fi

    # Step 9: Fix library rpaths
    log_info "Fixing library paths..."

    # Add rpath to executable if not already present
    install_name_tool -add_rpath "@executable_path/../Frameworks" "$MACOS_DIR/NullPlayer" 2>/dev/null || true

    # Fix libprojectM reference in executable
    install_name_tool -change "@rpath/libprojectM-4.4.dylib" "@executable_path/../Frameworks/libprojectM-4.4.dylib" "$MACOS_DIR/NullPlayer" 2>/dev/null || true

    # Update libprojectM's own install name
    install_name_tool -id "@executable_path/../Frameworks/libprojectM-4.dylib" "$FRAMEWORKS_DIR/libprojectM-4.dylib" 2>/dev/null || true

    # Fail the build if the executable or any bundled binary still links or searches a Homebrew or
    # /usr/local path: that library would be missing on a user's Mac.
    log_info "Checking for Homebrew references..."
    local bad=0 bin
    while IFS= read -r -d '' bin; do
        # grep -c, not grep -q: -q exits at the first match, and under pipefail otool's SIGPIPE
        # would then read as "clean". grep -c reads all of otool's output.
        # -arch all: otool documents the host's slice alone as its default for a universal file.
        if [[ $(otool -arch all -L "$bin" 2>/dev/null | grep -cE '^[[:space:]]+(/opt/homebrew|/usr/local)/' || true) -gt 0 ]] \
           || [[ $(otool -arch all -l "$bin" 2>/dev/null | grep -cE '^[[:space:]]+path (/opt/homebrew|/usr/local)/' || true) -gt 0 ]]; then
            log_error "$(basename "$bin") references a Homebrew or /usr/local path:"
            otool -arch all -L "$bin" | grep -E '^[[:space:]]+(/opt/homebrew|/usr/local)/' >&2 || true
            bad=1
        fi
    done < <({ printf '%s\0' "$MACOS_DIR/NullPlayer"; find "$FRAMEWORKS_DIR" -type f -print0; })
    if [[ $bad -ne 0 ]]; then
        log_error "Bundle still depends on Homebrew. Fix the build so it links only vendored or system libraries."
        exit 1
    fi
    log_success "No Homebrew references"
}

# Thin every Mach-O under the frameworks directory to the executable's architectures. VLCKit,
# projectM and ogg/vorbis are universal, and the app runs on one slice. Every bundled Mach-O must
# carry each of the executable's architectures or the build fails; files that already have only
# those are left alone. Runs before signing, which re-signs everything it changed.
# Usage: thin_bundled_binaries <macos dir> <frameworks dir>
thin_bundled_binaries() {
    local macos_dir="$1" frameworks_dir="$2"
    local exe_archs arch f archs
    exe_archs=$(lipo -archs "$macos_dir/NullPlayer") || { log_error "lipo failed on the executable"; exit 1; }
    local -a exe_list=($exe_archs)
    log_info "Thinning bundled binaries to the executable's architectures..."
    # One architecture: -thin writes a plain single-arch file. Several: -extract keeps a universal
    # file holding exactly the executable's slices.
    local -a thin_args=()
    if [[ ${#exe_list[@]} -eq 1 ]]; then
        thin_args=(-thin "$exe_archs")
    else
        for arch in "${exe_list[@]}"; do thin_args+=(-extract "$arch"); done
    fi
    while IFS= read -r -d '' f; do
        archs=$(lipo -archs "$f" 2>/dev/null) || continue
        local -a have=($archs)
        for arch in "${exe_list[@]}"; do
            if [[ " $archs " != *" $arch "* ]]; then
                log_error "$(basename "$f") has no $arch slice, which the executable needs"
                exit 1
            fi
        done
        if [[ ${#have[@]} -gt ${#exe_list[@]} ]]; then
            local mode; mode=$(stat -f %Lp "$f")
            if ! lipo "$f" "${thin_args[@]}" -output "$f.thin"; then
                log_error "lipo could not thin $(basename "$f") to $exe_archs"
                exit 1
            fi
            chmod "$mode" "$f.thin" && mv "$f.thin" "$f" || { log_error "could not replace $(basename "$f") with its thinned copy"; exit 1; }
        fi
    done < <(find "$frameworks_dir" -type f -print0)
    log_success "Bundled binaries are $exe_archs"
}

# Sign an assembled bundle inside-out (frameworks and dylibs, then the bundle) and verify it.
# Usage: sign_app_bundle <app> <codesign args...> [-- <args for the bundle only>]
sign_app_bundle() {
    local app="$1"; shift
    local args=()
    while [[ $# -gt 0 && "$1" != "--" ]]; do args+=("$1"); shift; done
    [[ $# -gt 0 ]] && shift
    local code
    for code in "$app/Contents/Frameworks/"*.framework "$app/Contents/Frameworks/"*.dylib; do
        [[ -e "$code" && ! -L "$code" ]] || continue
        codesign --force "${args[@]}" "$code"
    done
    codesign --force "${args[@]}" "$@" "$app"
    codesign --verify --deep --strict "$app"
}
