#!/usr/bin/env bash
# Build Spacey and wrap the executable in an .app bundle at build/Spacey.app.
#
# Env:
#   CONFIG          debug (default) or release
#   UNIVERSAL=1     build for arm64 and x86_64 (release builds use this)
#   BUILD_NUMBER    CFBundleVersion; default: number of commits on HEAD
#   SU_FEED_URL     Sparkle appcast URL; default: the public GitHub Pages feed
#   SIGN_IDENTITY   codesign identity; default "-" (ad hoc). scripts/release.sh signs for real.
#   SKIP_CORE=1     do not run scripts/build-core.sh (use whatever core library is there)
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG="${CONFIG:-debug}"
ARCH_ARGS=()
if [ "${UNIVERSAL:-0}" = 1 ]; then ARCH_ARGS=(--arch arm64 --arch x86_64); fi

VERSION="$(tr -d '[:space:]' < VERSION)"
BUILD_NUMBER="${BUILD_NUMBER:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"
# Kept from the Tauri app, so existing installs, settings and history carry over.
BUNDLE_ID=com.rakshit087.spacey
SU_FEED_URL="${SU_FEED_URL:-https://rakshit087.github.io/spacey/appcast.xml}"
# Public half of the Sparkle EdDSA key. The private half is in the maintainer's login keychain
# (generate_keys --account spacey) and in the SPARKLE_ED_PRIVATE_KEY CI secret.
SU_PUBLIC_ED_KEY=2uQm7upUbWX/gHizBhG458rVZl2Vs2t2pRuPGtF5kuA=

# 1. The Rust core. Package.swift always links core/target/universal/libspacey_core.a.
if [ "${SKIP_CORE:-0}" != 1 ] && [ -x scripts/build-core.sh ]; then
  scripts/build-core.sh
fi

# 2. The Swift app.
swift build -c "$CONFIG" ${ARCH_ARGS[@]+"${ARCH_ARGS[@]}"} --product Spacey
BIN_DIR="$(swift build -c "$CONFIG" ${ARCH_ARGS[@]+"${ARCH_ARGS[@]}"} --show-bin-path)"
APP=build/Spacey.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BIN_DIR/Spacey" "$APP/Contents/MacOS/Spacey"
# SwiftPM resource bundles, if any target declares resources.
for b in "$BIN_DIR"/*.bundle; do [ -e "$b" ] && ditto "$b" "$APP/Contents/Resources/$(basename "$b")"; done

# Sparkle. Spacey is not sandboxed, so Sparkle's XPC services are not needed; drop them (and the
# headers) so there is less to sign and ship.
FW="$APP/Contents/Frameworks/Sparkle.framework"
ditto "$BIN_DIR/Sparkle.framework" "$FW"
rm -rf "$FW/XPCServices" "$FW/Versions/B/XPCServices" \
       "$FW/Headers" "$FW/Versions/B/Headers" "$FW/PrivateHeaders" "$FW/Versions/B/PrivateHeaders" \
       "$FW/Modules" "$FW/Versions/B/Modules"

# App icon. If there is an Icon Composer document (Resources/Icon/Spacey.icon) and Xcode's
# actool, it gives macOS 26+ the Default, Dark and Tinted looks (Assets.car) plus a Spacey.icns
# for older systems. Otherwise use the flat Resources/Icon/icon.icns.
ICON_DOC=Resources/Icon/Spacey.icon
if [ -d "$ICON_DOC" ] && xcrun --find actool >/dev/null 2>&1; then
  xcrun actool "$ICON_DOC" --compile "$APP/Contents/Resources" --app-icon Spacey \
    --platform macosx --minimum-deployment-target 14.0 \
    --output-partial-info-plist "$(mktemp -d)/icon.plist" >/dev/null || true
fi
# actool can exit 0 yet write nothing (its errors go to the silenced plist): never ship without an icon.
if [ ! -f "$APP/Contents/Resources/Spacey.icns" ]; then
  echo "warning: no compiled icon; using Resources/Icon/icon.icns" >&2
  cp Resources/Icon/icon.icns "$APP/Contents/Resources/Spacey.icns"
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Spacey</string>
  <key>CFBundleDisplayName</key><string>Spacey</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleExecutable</key><string>Spacey</string>
  <key>CFBundleIconFile</key><string>Spacey</string>
  <key>CFBundleIconName</key><string>Spacey</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>NSHumanReadableCopyright</key><string>Copyright © 2026 Rakshit Arora. GPL-3.0-or-later.</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>SUFeedURL</key><string>$SU_FEED_URL</string>
  <key>SUPublicEDKey</key><string>$SU_PUBLIC_ED_KEY</string>
  <key>SUEnableAutomaticChecks</key><true/>
</dict></plist>
PLIST

# Sign inside-out (never --deep). Ad hoc by default; with a real identity, add the hardened
# runtime and a secure timestamp, which notarization needs.
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
SIGN_ARGS=(--force --sign "$SIGN_IDENTITY")
if [ "$SIGN_IDENTITY" != "-" ]; then SIGN_ARGS+=(--options runtime --timestamp); fi
codesign "${SIGN_ARGS[@]}" "$FW/Versions/B/Autoupdate"
codesign "${SIGN_ARGS[@]}" "$FW/Versions/B/Updater.app"
codesign "${SIGN_ARGS[@]}" "$FW"
codesign "${SIGN_ARGS[@]}" "$APP"
echo "$APP"
