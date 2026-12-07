#!/usr/bin/env bash
# Build the Rust core (core/) as a universal static library at
# core/target/universal/libspacey_core.a. Once it exists, `swift build` links it instead of the
# stub in Sources/CSpaceyCore/stub.c (see Package.swift).
#
# Env:
#   MACOSX_DEPLOYMENT_TARGET   default 14.0, the app's minimum macOS
set -euo pipefail
cd "$(dirname "$0")/.."

# rustup installs to ~/.cargo/bin without touching every shell's PATH.
if ! command -v cargo >/dev/null 2>&1 && [ -x "$HOME/.cargo/bin/cargo" ]; then
  export PATH="$HOME/.cargo/bin:$PATH"
fi
command -v cargo >/dev/null 2>&1 || { echo "cargo not found: install Rust from https://rustup.rs" >&2; exit 1; }

export MACOSX_DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-14.0}"
TARGETS=(aarch64-apple-darwin x86_64-apple-darwin)

if command -v rustup >/dev/null 2>&1; then
  INSTALLED="$(rustup target list --installed)"
  for target in "${TARGETS[@]}"; do
    grep -qx "$target" <<<"$INSTALLED" || rustup target add "$target"
  done
fi

LIBS=()
for target in "${TARGETS[@]}"; do
  # Only the staticlib: emitting the rlib alongside it skips LTO and makes the archive ~6x larger.
  cargo rustc --release --locked --manifest-path core/Cargo.toml --lib --crate-type staticlib \
    --target "$target"
  LIBS+=("core/target/$target/release/libspacey_core.a")
done

OUT=core/target/universal
mkdir -p "$OUT"
lipo -create "${LIBS[@]}" -output "$OUT/libspacey_core.a"
echo "Built $OUT/libspacey_core.a ($(lipo -archs "$OUT/libspacey_core.a"))"
