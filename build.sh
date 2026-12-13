#!/bin/sh
set -eu

cd "$(dirname "$0")"
build="./build"
app="$build/骑行日历.app"
mkdir -p "$build"
stage="$(mktemp -d "$PWD/build/.stage.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
bundle="$stage/骑行日历.app"
mkdir -p "$bundle/Contents/MacOS"

swift_compiler="$(xcrun --find swiftc)"
swift_root="$(dirname "$swift_compiler")/.."
swift_headers="$swift_root/include/swift"
set -- -target "$(uname -m)-apple-macosx14.0" -whole-module-optimization \
    -module-cache-path "$build/ModuleCacheResource"
if [ -f "$swift_headers/module.modulemap" ] && [ -f "$swift_headers/bridging.modulemap" ] && \
   [ "$(sed '/Copyright/d' "$swift_headers/module.modulemap")" = "$(sed '/Copyright/d' "$swift_headers/bridging.modulemap")" ]; then
    # Present one SwiftBridging map to Swift without changing the system toolchain.
    mirror="$PWD/build/Toolchain/usr"
    mkdir -p "$mirror/include/swift" "$mirror/lib/swift"
    ln -sfn "$swift_headers/bridging.modulemap" "$swift_headers/bridging" "$mirror/include/swift/"
    for file in "$swift_root"/lib/swift/*; do ln -sfn "$file" "$mirror/lib/swift/"; done
    set -- "$@" -resource-dir "$mirror/lib/swift"
fi
swiftc -sdk "$(xcrun --show-sdk-path)" "$@" Sources/*.swift -o "$bundle/Contents/MacOS/RideCalendar"
cat > "$bundle/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>local.ridecalendar</string>
    <key>CFBundleName</key><string>骑行日历</string>
    <key>CFBundleExecutable</key><string>RideCalendar</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>CFBundleShortVersionString</key><string>0.1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
/usr/bin/codesign --force --sign - "$bundle"
/usr/bin/codesign --verify --strict "$bundle"
mkdir -p "$app"
if [ -d "$app/Contents" ]; then mv "$app/Contents" "$stage/previous-Contents"; fi
if ! mv "$bundle/Contents" "$app/Contents"; then
    if [ -d "$stage/previous-Contents" ]; then mv "$stage/previous-Contents" "$app/Contents"; fi
    exit 1
fi
printf '%s\n' "$PWD/${app#./}"
