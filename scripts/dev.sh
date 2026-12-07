#!/usr/bin/env bash
# Dev loop: build Spacey, launch it, and rebuild + relaunch whenever a Swift file under Sources/
# or a Rust file under core/ changes. bundle.sh rebuilds the core when scripts/build-core.sh
# exists; without the core library the app runs on the stub core with sample data.
# Usage: scripts/dev.sh
# Ctrl-C stops the watcher and quits the app.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
WATCH=(Sources Package.swift)
[ -d core ] && WATCH+=(core)

APP=build/Spacey.app
BIN="$APP/Contents/MacOS/Spacey"
STAMP="$(mktemp -t spacey-dev)"
PID=""

stop_app() {
  if [ -n "$PID" ] && kill -0 "$PID" 2>/dev/null; then
    kill "$PID" 2>/dev/null
    for _ in 1 2 3 4 5 6 7 8 9 10; do kill -0 "$PID" 2>/dev/null || break; sleep 0.2; done
    kill -9 "$PID" 2>/dev/null
  fi
  PID=""
}

build_and_launch() {
  touch "$STAMP"
  echo "==> $(date +%H:%M:%S) building"
  if ! scripts/bundle.sh; then
    echo "==> build failed; app left as is. Fix and save to retry."
    return
  fi
  stop_app
  # Run the binary directly so its stdout/stderr land in this terminal.
  "$BIN" &
  PID=$!
  echo "==> launched Spacey (pid $PID). Watching Sources/ and core/ for changes..."
}

trap 'stop_app; rm -f "$STAMP"; exit 0' INT TERM

build_and_launch
while true; do
  sleep 1
  if [ -n "$(find "${WATCH[@]}" -newer "$STAMP" -type f \( -name '*.swift' -o -name 'Package.swift' -o -name '*.rs' -o -name 'Cargo.toml' \) -not -path 'core/target/*' -print -quit)" ]; then
    sleep 0.3 # let multi-file saves settle
    build_and_launch
  fi
done
