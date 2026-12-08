# Architecture

Spacey is a native macOS app (SwiftUI and AppKit) on top of a Rust cleaning engine.

```
core/                         Rust crate `spacey-core`: scan rules, scanner, deletion, state.json
  -> core/target/universal/libspacey_core.a   (scripts/build-core.sh, arm64 + x86_64)
Sources/CSpaceyCore/          C header spacey_core.h: the contract between Rust and Swift
Sources/SpaceyKit/            Swift models, CleanerBackend protocol, RustBackend, MockBackend
Sources/Spacey/               The app: windows, views, themes, updater (Sparkle)
scripts/                      build-core.sh, bundle.sh, dev.sh, release.sh, release-local.sh
site/                         the website, published to GitHub Pages with the Sparkle appcast
```

## The Rust–Swift boundary

`Sources/CSpaceyCore/include/spacey_core.h` documents every function. Calls block and return a
JSON envelope (`{"ok": ...}` or `{"error": "..."}`) that the caller frees with
`spacey_string_free`. Progress arrives through a C callback. `RustBackend` wraps this in
`async` Swift and decodes with `.convertFromSnakeCase`.

Every build links `libspacey_core.a`, so run `scripts/build-core.sh` before `swift build`.
`SPACEY_MOCK=1` runs the app on `MockBackend`'s sample data instead.

## Building and releasing

`scripts/bundle.sh` builds the core and the app into `build/Spacey.app` (Sparkle inside, signed
inside-out). `scripts/release.sh` makes the notarized DMG. See [RELEASING.md](RELEASING.md).
