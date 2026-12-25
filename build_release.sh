#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
BUILD_ROOT="$ROOT_DIR/.build"
DIST_DIR="$ROOT_DIR/dist"
ARM_SCRATCH="$BUILD_ROOT/release-arm64"
INTEL_SCRATCH="$BUILD_ROOT/release-x86_64"
APP_BUNDLE="$DIST_DIR/HyperTrack.app"
APP_EXECUTABLE="$APP_BUNDLE/Contents/MacOS/HyperTrack"

swift build \
    --package-path "$ROOT_DIR" \
    --scratch-path "$ARM_SCRATCH" \
    -c release \
    --triple arm64-apple-macosx13.0
ARM_BIN_DIR="$(swift build \
    --package-path "$ROOT_DIR" \
    --scratch-path "$ARM_SCRATCH" \
    -c release \
    --triple arm64-apple-macosx13.0 \
    --show-bin-path)"

swift build \
    --package-path "$ROOT_DIR" \
    --scratch-path "$INTEL_SCRATCH" \
    -c release \
    --triple x86_64-apple-macosx13.0
INTEL_BIN_DIR="$(swift build \
    --package-path "$ROOT_DIR" \
    --scratch-path "$INTEL_SCRATCH" \
    -c release \
    --triple x86_64-apple-macosx13.0 \
    --show-bin-path)"
ARM_BINARY="$ARM_BIN_DIR/HyperTrackpad"
INTEL_BINARY="$INTEL_BIN_DIR/HyperTrackpad"

if [[ ! -x "$ARM_BINARY" || ! -x "$INTEL_BINARY" ]]; then
    echo "Release binaries were not produced for both architectures." >&2
    exit 1
fi

mkdir -p "$APP_BUNDLE/Contents/MacOS"
lipo -create "$ARM_BINARY" "$INTEL_BINARY" -output "$APP_EXECUTABLE.tmp"
chmod 755 "$APP_EXECUTABLE.tmp"
mv -f "$APP_EXECUTABLE.tmp" "$APP_EXECUTABLE"

cat > "$APP_BUNDLE/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>HyperTrack</string>
    <key>CFBundleDisplayName</key>
    <string>HyperTrack</string>
    <key>CFBundleIdentifier</key>
    <string>com.hypertrack.app</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleExecutable</key>
    <string>HyperTrack</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST
printf 'APPL????' > "$APP_BUNDLE/Contents/PkgInfo"
codesign --force --deep --sign - "dist/HyperTrack.app"

mkdir -p "$DIST_DIR"
STAGING_DIR="$(mktemp -d "${TMPDIR:-/tmp}/HyperTrack-release.XXXXXX")"
trap 'rm -rf "$STAGING_DIR"' EXIT
ditto "$APP_BUNDLE" "$STAGING_DIR/HyperTrack.app"
ln -s /Applications "$STAGING_DIR/Applications"
hdiutil create \
    -volname HyperTrack \
    -srcfolder "$STAGING_DIR" \
    -ov \
    -format UDZO \
    "$DIST_DIR/HyperTrack.dmg"

echo "Created $APP_BUNDLE and $DIST_DIR/HyperTrack.dmg"
