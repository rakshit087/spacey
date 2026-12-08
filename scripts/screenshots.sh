#!/usr/bin/env bash
# Make the README and site screenshots from mock data, light and dark, into docs/screenshots/.
#
# Uses `screencapture -l <window>` so the pictures show the real window (toolbar glass, shadow).
# The terminal that runs this needs Screen Recording permission (System Settings > Privacy &
# Security > Screen & System Audio Recording), and the screen must be unlocked.
#
# Usage: scripts/screenshots.sh            (rebuilds build/Spacey.app first)
#        SKIP_BUILD=1 scripts/screenshots.sh
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=docs/screenshots
WAIT="${WAIT:-7}"
[ "${SKIP_BUILD:-0}" = 1 ] || SKIP_CORE="${SKIP_CORE:-0}" scripts/bundle.sh >/dev/null
BIN=build/Spacey.app/Contents/MacOS/Spacey
mkdir -p "$OUT"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cat > "$WORK/winid.swift" <<'SWIFT'
import CoreGraphics
let pid = Int32(CommandLine.arguments[1])!
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
let windows = list.filter { ($0[kCGWindowOwnerPID as String] as? Int32) == pid && ($0[kCGWindowLayer as String] as? Int) == 0 }
if let w = windows.first, let n = w[kCGWindowNumber as String] { print(n) }
SWIFT
swiftc -O "$WORK/winid.swift" -o "$WORK/winid"

# name | extra env. The accent is passed as a launch argument so the user's choice is untouched.
SHOTS=(
  "cleaner|SPACEY_PHASE=review"
  "idle|"
  "activity|SPACEY_SCREEN=activity"
)

for appearance in light dark; do
  for shot in "${SHOTS[@]}"; do
    name="${shot%%|*}"; extra="${shot#*|}"
    # shellcheck disable=SC2086
    env SPACEY_MOCK=1 SPACEY_APPEARANCE="$appearance" $extra "$BIN" -accentTheme spacey >/dev/null 2>&1 &
    pid=$!
    sleep "$WAIT"
    id="$("$WORK/winid" "$pid" || true)"
    if [ -n "$id" ] && screencapture -x -o -l "$id" "$OUT/$name-$appearance.png"; then
      echo "$OUT/$name-$appearance.png"
    else
      echo "could not capture $name ($appearance): is Screen Recording allowed and the screen unlocked?" >&2
    fi
    kill "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
  done
done

if command -v oxipng >/dev/null; then oxipng -q -o 4 --strip safe "$OUT"/*.png; fi
