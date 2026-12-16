#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

mkdir -p .build/cache/clang .build/cache/swift
export CLANG_MODULE_CACHE_PATH="$PWD/.build/cache/clang"
export SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.build/cache/swift"

mode=${1:---run}
case "$mode" in
    --test)
        test_args=(--disable-sandbox --disable-xctest)
        developer_dir=$(xcode-select -p)
        testing_plugin="$developer_dir/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib"
        if [[ "$developer_dir" == */CommandLineTools && -f "$testing_plugin" ]]; then
            test_args+=(-Xswiftc -load-plugin-library -Xswiftc "$testing_plugin")
        fi
        exec swift test "${test_args[@]}"
        ;;
    --run|--build|--verify|--zip|--dmg) ;;
    *) echo 'Usage: script/build_and_run.sh [--run|--build|--verify|--test|--zip|--dmg]' >&2; exit 2 ;;
esac

configuration=debug
architectures=("$(uname -m)")
output=${SAYTUCK_OUTPUT_DIR:-"$PWD/dist"}
if [[ "$mode" == --zip || "$mode" == --dmg ]]; then
    configuration=release
    architectures=(arm64 x86_64)
    output="$output/release"
fi
if [[ -n "${SAYTUCK_NOTARY_PROFILE:-}" && -z "${SAYTUCK_SIGNING_IDENTITY:-}" ]]; then
    echo 'Set SAYTUCK_SIGNING_IDENTITY to a Developer ID Application identity before notarizing.' >&2
    exit 2
fi

app="$output/br0.app"
mkdir -p "$output"
stage=$(mktemp -d "$output/.stage.XXXXXX")
trap 'rm -rf "$stage"' EXIT
staged_app="$stage/br0.app"
mkdir -p "$staged_app/Contents/MacOS" "$staged_app/Contents/Resources"

binaries=()
for architecture in "${architectures[@]}"; do
    build_args=(--disable-sandbox --arch "$architecture" -c "$configuration")
    if [[ "$configuration" == release ]]; then
        build_args+=(--build-system native --scratch-path ".build/local-release/$architecture")
    fi
    swift build "${build_args[@]}" --product VoiceForge >&2
    bin_path=$(swift build "${build_args[@]}" --show-bin-path)
    binaries+=("$bin_path/VoiceForge")
done
if [[ "$configuration" == release ]]; then
    lipo -create "${binaries[@]}" -output "$staged_app/Contents/MacOS/br0"
    chmod 755 "$staged_app/Contents/MacOS/br0"
else
    install -m 755 "${binaries[0]}" "$staged_app/Contents/MacOS/br0"
fi
cp packaging/Info.plist "$staged_app/Contents/Info.plist"
cp packaging/br0.icns "$staged_app/Contents/Resources/br0.icns"
ditto Sources/VoiceForge/Resources/Fonts "$staged_app/Contents/Resources/Fonts"
ditto ThirdParty/Kawarp "$staged_app/Contents/Resources/Kawarp"
ditto ThirdParty/thinking-orbs "$staged_app/Contents/Resources/ThinkingOrbs"
mkdir -p "$staged_app/Contents/Resources/Rune"
cp ThirdParty/Rune/LICENSE ThirdParty/Rune/provenance.json "$staged_app/Contents/Resources/Rune/"
./script/build_media_adapter.sh "$staged_app" "${architectures[@]}"
plutil -lint "$staged_app/Contents/Info.plist" >&2

if [[ -z "${SAYTUCK_SIGNING_IDENTITY:-}" ]] && security find-identity -v -p codesigning 2>/dev/null | grep -q "BR0 Local Signing"; then
    SAYTUCK_SIGNING_IDENTITY="BR0 Local Signing"
fi

if [[ -n "${SAYTUCK_SIGNING_IDENTITY:-}" ]]; then
    codesign --force --options runtime --entitlements packaging/br0.entitlements --sign "$SAYTUCK_SIGNING_IDENTITY" "$staged_app"
else
    codesign --force --entitlements packaging/br0.entitlements --sign - "$staged_app"
fi
codesign --verify --strict --verbose=2 "$staged_app"

if [[ -d "$app" ]]; then
    if [[ "$configuration" == debug ]]; then swift script/check_window.swift "$app" --quit; fi
    mv "$app" "$stage/previous.app"
fi
if ! mv "$staged_app" "$app"; then
    if [[ -d "$stage/previous.app" ]]; then mv "$stage/previous.app" "$app"; fi
    exit 1
fi

version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' packaging/Info.plist)
case "$mode" in
    --run|--verify)
        swift script/check_window.swift "$app" --check-launch
        open "$app"
        if [[ "$mode" == --verify ]]; then swift script/check_window.swift "$app"; fi
        ;;
    --zip)
        archive="$stage/br0-$version.zip"
        ditto -c -k --keepParent "$app" "$archive"
        if [[ -n "${SAYTUCK_NOTARY_PROFILE:-}" ]]; then
            xcrun notarytool submit "$archive" --keychain-profile "$SAYTUCK_NOTARY_PROFILE" --wait
            xcrun stapler staple "$app"
            xcrun stapler validate "$app"
            rm "$archive"
            ditto -c -k --keepParent "$app" "$archive"
        fi
        unzip -tq "$archive"
        mv -f "$archive" "$output/br0-$version.zip"
        printf '%s\n' "$output/br0-$version.zip"
        ;;
    --dmg)
        mkdir "$stage/image"
        ditto "$app" "$stage/image/br0.app"
        ln -s /Applications "$stage/image/Applications"
        image="$stage/br0-$version.dmg"
        hdiutil create -volname br0 -srcfolder "$stage/image" -format UDZO "$image"
        if [[ -n "${SAYTUCK_SIGNING_IDENTITY:-}" ]]; then
            codesign --force --sign "$SAYTUCK_SIGNING_IDENTITY" "$image"
        fi
        if [[ -n "${SAYTUCK_NOTARY_PROFILE:-}" ]]; then
            xcrun notarytool submit "$image" --keychain-profile "$SAYTUCK_NOTARY_PROFILE" --wait
            xcrun stapler staple "$image"
            xcrun stapler validate "$image"
        fi
        hdiutil verify "$image"
        mv -f "$image" "$output/br0-$version.dmg"
        printf '%s\n' "$output/br0-$version.dmg"
        ;;
esac
printf '%s\n' "$app"
