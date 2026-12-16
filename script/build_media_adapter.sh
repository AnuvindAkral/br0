#!/bin/bash
set -euo pipefail

# Build the pinned BSD-3-Clause source rather than redistributing another
# notch app's helper. This script takes a staged .app and optional architectures.
app_path=${1:?"Usage: build_media_adapter.sh STAGED_APP [arm64 x86_64]"}
shift
project_path=$(cd "$(dirname "$0")/.." && pwd)
vendor_path="$project_path/ThirdParty/mediaremote-adapter"
framework_path="$app_path/Contents/Frameworks/MediaRemoteAdapter.framework"
resources_path="$app_path/Contents/Resources/SystemMedia"
mkdir -p "$framework_path/Versions/A/Resources" "$resources_path"
if [[ $# -eq 0 ]]; then set -- "$(uname -m)"; fi
arch_args=()
for architecture in "$@"; do
    case "$architecture" in arm64|x86_64) ;; *) echo "Unsupported media adapter architecture" >&2; exit 1;; esac
    arch_args+=(-arch "$architecture")
done
sources=("$vendor_path"/src/adapter/*.m "$vendor_path"/src/private/*.m "$vendor_path"/src/utility/*.m)
xcrun clang -dynamiclib -fobjc-arc -fvisibility=default \
    -mmacosx-version-min=14.0 "${arch_args[@]}" \
    -I "$vendor_path/include" -I "$vendor_path/src" \
    -framework Foundation -framework AppKit -framework UniformTypeIdentifiers \
    -framework ImageIO -framework CoreServices \
    -install_name @rpath/MediaRemoteAdapter.framework/Versions/A/MediaRemoteAdapter \
    "${sources[@]}" -o "$framework_path/Versions/A/MediaRemoteAdapter"
cat > "$framework_path/Versions/A/Resources/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.vandenbe.MediaRemoteAdapter</string>
<key>CFBundleExecutable</key><string>MediaRemoteAdapter</string>
<key>CFBundlePackageType</key><string>FMWK</string>
<key>CFBundleVersion</key><string>0.1.0</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
</dict></plist>
PLIST
ln -sfn A "$framework_path/Versions/Current"
ln -sfn Versions/Current/MediaRemoteAdapter "$framework_path/MediaRemoteAdapter"
ln -sfn Versions/Current/Resources "$framework_path/Resources"
install -m 644 "$vendor_path/bin/mediaremote-adapter.pl" "$resources_path/mediaremote-adapter.pl"
install -m 644 "$vendor_path/LICENSE" "$resources_path/LICENSE"
install -m 644 "$vendor_path/VENDORED.md" "$resources_path/VENDORED.md"
if [[ -n ${SAYTUCK_SIGNING_IDENTITY:-} ]]; then
    codesign --force --options runtime --timestamp --sign "$SAYTUCK_SIGNING_IDENTITY" "$framework_path"
else
    codesign --force --sign - "$framework_path"
fi
codesign --verify --strict "$framework_path"
