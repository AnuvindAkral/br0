#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

root="$PWD/.build"
export CLANG_MODULE_CACHE_PATH="$root/cache/clang"
export SWIFTPM_MODULECACHE_OVERRIDE="$root/cache/swift"
mkdir -p "$CLANG_MODULE_CACHE_PATH" "$SWIFTPM_MODULECACHE_OVERRIDE"
options=(--disable-sandbox --cache-path "$root/cache/spm" --manifest-cache local
         --config-path "$root/config" --security-path "$root/security")
case "${1:---zip}" in
    --test)
        plugin="$(xcode-select -p)/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib"
        if [[ "$plugin" == */CommandLineTools/* && -f "$plugin" ]]; then
            options+=(-Xswiftc -load-plugin-library -Xswiftc "$plugin")
        fi
        exec swift test "${options[@]}" --disable-xctest --scratch-path "$root/tests"
        ;;
    --zip) ;;
    *) echo "Usage: bash build.sh [--test|--zip]" >&2; exit 2 ;;
esac

out="$root/local"
mkdir -p "$out"
stage=$(mktemp -d "$out/stage.XXXXXX")
trap 'rm -rf "$stage"' EXIT
name="br0 Island"
app="$stage/$name.app"
resources="$app/Contents/Resources"
binary="$app/Contents/MacOS/$name"
mkdir -p "$resources/Fonts" "$app/Contents/MacOS"
parts=()
for arch in arm64 x86_64; do
    args=("${options[@]}" --build-system native --scratch-path "$root/release-$arch" --arch "$arch" -c release)
    swift build "${args[@]}" --product Island
    parts+=("$(swift build "${args[@]}" --show-bin-path)/Island")
done
lipo -create "${parts[@]}" -output "$binary"
cp packaging/Info.plist "$app/Contents/"
# Reuse just the brand assets from the checkout, never the parent executable.
cp ../packaging/br0.icns "$resources/"
cp ../Sources/VoiceForge/Resources/Fonts/{BricolageGrotesque.ttf,OFL.txt} "$resources/Fonts/"
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict --all-architectures "$app"
architectures=$(lipo -archs "$binary")
echo "Architectures: $architectures"
[[ "$architectures" == "arm64 x86_64" || "$architectures" == "x86_64 arm64" ]]
"$binary" --self-check

version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
zip="br0-Island-$version-universal.zip"
ditto -c -k --norsrc --noextattr --noacl --keepParent "$app" "$stage/$zip"
unzip -tq "$stage/$zip"
ditto -x -k "$stage/$zip" "$stage/unpacked"
restored="$stage/unpacked/$name.app"
codesign --verify --strict --all-architectures "$restored"
cmp "$binary" "$restored/Contents/MacOS/$name"
"$restored/Contents/MacOS/$name" --self-check
if [[ -e "$out/$name.app" ]]; then
    mv "$out/$name.app" "$stage/previous.app"
fi
mv "$app" "$out/"
mv "$stage/$zip" "$out/"
printf '%s\n' "$out/$name.app" "$out/$zip"
