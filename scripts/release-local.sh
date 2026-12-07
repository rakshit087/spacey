#!/usr/bin/env bash
# Publish a release of Spacey from this Mac.
#
# Signed: set SIGN_IDENTITY ("Developer ID Application: ..."). NOTARY_PROFILE picks the profile
# saved with `xcrun notarytool store-credentials` (default: cove, which works for the same team).
# Without SIGN_IDENTITY the build is ad hoc signed and not notarized, and the release notes and
# cask say so.
#
# It builds dist/Spacey-<version>.dmg, creates the GitHub release v<version>, adds the update to
# the Sparkle appcast on gh-pages (signed with the EdDSA key in the login keychain, account
# "spacey"), and writes Casks/spacey.rb in rakshit087/homebrew-tap.
#
# Old Tauri app (0.1.x): it updates itself from
#   https://github.com/rakshit087/spacey/releases/latest/download/latest.json
# and checks a minisign signature made with the Tauri updater key. When that key is given
# (TAURI_SIGNING_PRIVATE_KEY, the key text, or TAURI_SIGNING_PRIVATE_KEY_PATH, a file; plus
# TAURI_SIGNING_PRIVATE_KEY_PASSWORD if it has one), this release also carries
# Spacey.app.tar.gz, its .sig and latest.json, so old installs update straight into the native
# app. Without the key, old installs stay on 0.1.x until the user downloads the new DMG.
#
# The release notes are the VERSION's section of CHANGELOG.md.
#
# Usage: [SIGN_IDENTITY=... NOTARY_PROFILE=...] [TAURI_SIGNING_PRIVATE_KEY_PATH=...] \
#          scripts/release-local.sh   (needs gh with push access)
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="$(tr -d '[:space:]' < VERSION)"
TAG="v$VERSION"
REPO=rakshit087/spacey
TAP=rakshit087/homebrew-tap
DMG="dist/Spacey-$VERSION.dmg"
TARBALL=dist/Spacey.app.tar.gz
SPARKLE_BIN=.build/artifacts/sparkle/Sparkle/bin
TAURI_CLI="@tauri-apps/cli@2.11.4" # the version the Tauri app was built with
WORK="$(mktemp -d)"
trap 'git worktree remove --force "$WORK/pages" 2>/dev/null || true; rm -rf "$WORK"' EXIT

if gh release view "$TAG" -R "$REPO" >/dev/null 2>&1; then
  echo "Release $TAG already exists. Bump VERSION first." >&2; exit 1
fi

SIGNED=0
if [ -n "${SIGN_IDENTITY:-}" ]; then SIGNED=1; NOTARY_PROFILE="${NOTARY_PROFILE:-cove}"; fi

TAURI_MIGRATION=0
if [ -n "${TAURI_SIGNING_PRIVATE_KEY:-}" ] || [ -n "${TAURI_SIGNING_PRIVATE_KEY_PATH:-}" ]; then
  TAURI_MIGRATION=1
  command -v npx >/dev/null || { echo "npx (Node.js) is needed to sign the Tauri update" >&2; exit 1; }
else
  echo "warning: no Tauri updater key; old 0.1.x installs will not update to $VERSION by themselves" >&2
fi

echo "==> Building $DMG (signed: $SIGNED)"
if [ "$SIGNED" = 1 ]; then SIGN_IDENTITY="$SIGN_IDENTITY" NOTARY_PROFILE="$NOTARY_PROFILE" scripts/release.sh
else DRY_RUN=1 scripts/release.sh; fi
SHA="$(cut -d' ' -f1 "$DMG.sha256")"

# This version's section of CHANGELOG.md, without its heading.
awk -v v="$VERSION" '$0 ~ "^## \\[" v "\\]" {on=1; next} on && /^## \[/ {exit} on' CHANGELOG.md > "$WORK/changes.md"
if [ ! -s "$WORK/changes.md" ]; then echo "CHANGELOG.md has no section for $VERSION" >&2; exit 1; fi

ASSETS=("$DMG" "$DMG.sha256")
if [ "$TAURI_MIGRATION" = 1 ]; then
  echo "==> Signing the update for the old Tauri app"
  # Reads TAURI_SIGNING_PRIVATE_KEY(_PATH) and TAURI_SIGNING_PRIVATE_KEY_PASSWORD from the env.
  # Writes $TARBALL.sig. Output goes to /dev/null so nothing about the key reaches the log.
  npx --yes "$TAURI_CLI" signer sign "$TARBALL" >/dev/null
  [ -s "$TARBALL.sig" ] || { echo "Tauri signing produced no $TARBALL.sig" >&2; exit 1; }
  # The universal app serves both Apple silicon and Intel. No Windows entry: the native app is
  # Mac only, so Windows installs of 0.1.x find no update and stay as they are.
  URL="https://github.com/$REPO/releases/download/$TAG/Spacey.app.tar.gz" \
  SIG_FILE="$TARBALL.sig" VERSION="$VERSION" \
  python3 -I -c '
import json, os, datetime
sig = open(os.environ["SIG_FILE"]).read().strip()
entry = {"signature": sig, "url": os.environ["URL"]}
print(json.dumps({
    "version": os.environ["VERSION"],
    "notes": "Spacey is now a native Mac app: faster, smaller, and it updates itself from here on.",
    "pub_date": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    "platforms": {"darwin-aarch64": entry, "darwin-x86_64": entry},
}, indent=2))' > dist/latest.json
  ASSETS+=("$TARBALL" "$TARBALL.sig" dist/latest.json)
fi

echo "==> Publishing the GitHub release"
{
  if [ "$SIGNED" = 0 ]; then
cat <<NOTES
This build is **not signed by Apple** yet. The first time you open Spacey, macOS says it can't check it for malware. Open it once, then go to **System Settings → Privacy & Security** and click **Open Anyway**. Or run this once:

\`\`\`bash
xattr -dr com.apple.quarantine /Applications/Spacey.app
\`\`\`

Spacey updates itself from here on, including to signed builds when they come.
NOTES
    echo
  fi
  cat "$WORK/changes.md"
  echo
  echo "Install with Homebrew: \`brew install --cask rakshit087/tap/spacey\`, or download the DMG below and drag Spacey to Applications."
} > "$WORK/notes.md"
gh release create "$TAG" "${ASSETS[@]}" -R "$REPO" --target "$(git rev-parse HEAD)" \
  --title "Spacey: Cleaner for Mac $VERSION" --notes-file "$WORK/notes.md"

echo "==> Updating the appcast on gh-pages"
git fetch -q origin gh-pages
git worktree add -q --detach "$WORK/pages" origin/gh-pages
mkdir -p "$WORK/feed"
[ -f "$WORK/pages/appcast.xml" ] && cp "$WORK/pages/appcast.xml" "$WORK/feed/"
cp "$DMG" "$WORK/feed/"
"$SPARKLE_BIN/generate_appcast" --account spacey \
  --download-url-prefix "https://github.com/$REPO/releases/download/$TAG/" \
  --link "https://github.com/$REPO" \
  --full-release-notes-url "https://github.com/$REPO/releases" \
  --maximum-deltas 0 "$WORK/feed"
cp "$WORK/feed/appcast.xml" "$WORK/pages/appcast.xml"
(cd "$WORK/pages" && git add appcast.xml && git commit -qm "appcast: Spacey $VERSION" && git push -q origin HEAD:gh-pages)

echo "==> Updating the Homebrew tap"
gh repo clone "$TAP" "$WORK/tap" -- -q
mkdir -p "$WORK/tap/Casks"
sed -e "s/@VERSION@/$VERSION/" -e "s/@SHA256@/$SHA/" packaging/homebrew/spacey.rb \
  | awk -v unsigned=$((1 - SIGNED)) '{print} unsigned && /^  app "Spacey.app"$/ {print ""; print "  caveats <<~EOS"; print "    Spacey is not signed by Apple yet. Before the first launch, run:"; print "      xattr -dr com.apple.quarantine #{appdir}/Spacey.app"; print "    or open it once and click Open Anyway in System Settings > Privacy & Security."; print "  EOS"}' \
  | sed '/^# /d' > "$WORK/tap/Casks/spacey.rb"
(cd "$WORK/tap" && git add Casks/spacey.rb && git commit -qm "spacey $VERSION" && git push -q)

echo "Done: https://github.com/$REPO/releases/tag/$TAG"
