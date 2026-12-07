#!/usr/bin/env bash
# Build a release of Spacey: universal, signed with Developer ID, notarized and stapled.
# Writes to dist/:
#   Spacey-<version>.dmg (+ .sha256)  for GitHub Releases, Sparkle and the Homebrew cask
#   Spacey.app.tar.gz                 the stapled app, for the one-time update of the old
#                                     Tauri app (0.1.x); release-local.sh signs and uploads it
#
# Env:
#   SIGN_IDENTITY     "Developer ID Application: Name (TEAMID)". Required unless DRY_RUN=1.
#   Notary credentials, one of:
#     NOTARY_PROFILE  a profile saved with `xcrun notarytool store-credentials`, or
#     ASC_KEY_PATH, ASC_KEY_ID, ASC_ISSUER_ID   an App Store Connect API key (.p8)
#   DRY_RUN=1         ad hoc signing, no notarization: checks the packaging only.
#   BUILD_NUMBER      passed to bundle.sh (CI sets it).
#   REUSE_APP=1       keep build/Spacey.app as built, signed and notarized by an earlier run
#                     (for example after notarytool timed out), and only staple it.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="$(tr -d '[:space:]' < VERSION)"
DRY_RUN="${DRY_RUN:-0}"
if [ "$DRY_RUN" = 1 ]; then
  SIGN_IDENTITY=-
elif [ -z "${SIGN_IDENTITY:-}" ]; then
  echo "SIGN_IDENTITY is not set (or use DRY_RUN=1)" >&2; exit 1
fi

notarize() { # <file>
  if [ "$DRY_RUN" = 1 ]; then echo "dry run: skip notarizing $1"; return; fi
  local auth
  if [ -n "${NOTARY_PROFILE:-}" ]; then
    auth=(--keychain-profile "$NOTARY_PROFILE")
  else
    auth=(--key "${ASC_KEY_PATH:?}" --key-id "${ASC_KEY_ID:?}" --issuer "${ASC_ISSUER_ID:?}")
  fi
  xcrun notarytool submit "$1" "${auth[@]}" --wait --timeout 4h
}

APP=build/Spacey.app
DIST=dist
if [ "${REUSE_APP:-0}" = 1 ]; then
  echo "==> Reusing $APP"
  xcrun stapler staple "$APP"
  rm -rf "$DIST" && mkdir -p "$DIST"
else
  echo "==> Building Spacey $VERSION (universal, release)"
  CONFIG=release UNIVERSAL=1 SIGN_IDENTITY="$SIGN_IDENTITY" scripts/bundle.sh

  # Do not ship rpaths that point into the build machine's checkout.
  BIN="$APP/Contents/MacOS/Spacey"
  for rp in $(otool -l "$BIN" | awk '/LC_RPATH/{getline; getline; print $2}' | grep "^$PWD" || true); do
    install_name_tool -delete_rpath "$rp" "$BIN"
  done
  if [ "$DRY_RUN" = 1 ]; then codesign --force --sign - "$APP"
  else codesign --force --sign "$SIGN_IDENTITY" --options runtime --timestamp "$APP"; fi
  codesign --verify --deep --strict --verbose=2 "$APP"
  lipo -archs "$BIN"

  rm -rf "$DIST" && mkdir -p "$DIST"

  # 1. Notarize and staple the app itself, so a copy taken out of the DMG opens offline too.
  echo "==> Notarizing the app"
  ditto -c -k --keepParent "$APP" "$DIST/Spacey-notarize.zip"
  notarize "$DIST/Spacey-notarize.zip"
  rm "$DIST/Spacey-notarize.zip"
  if [ "$DRY_RUN" != 1 ]; then xcrun stapler staple "$APP"; fi
fi

# 2. The DMG: the app plus a link to /Applications.
echo "==> Making the DMG"
DMG="$DIST/Spacey-$VERSION.dmg"
STAGE="$(mktemp -d)"
ditto "$APP" "$STAGE/Spacey.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "Spacey $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null
rm -rf "$STAGE"
if [ "$DRY_RUN" != 1 ]; then
  codesign --force --sign "$SIGN_IDENTITY" --timestamp "$DMG"
  notarize "$DMG"
  xcrun stapler staple "$DMG"
  spctl --assess --type open --context context:primary-signature -vv "$DMG"
  spctl --assess --type execute -vv "$APP"
fi
shasum -a 256 "$DMG" | tee "$DMG.sha256"

# 3. The app as the old Tauri updater expects it: a gzipped tar with Spacey.app at the top.
COPYFILE_DISABLE=1 tar -czf "$DIST/Spacey.app.tar.gz" -C "$(dirname "$APP")" Spacey.app
echo "$DMG"
