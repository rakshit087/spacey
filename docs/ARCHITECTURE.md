# Architecture

Spacey is a native macOS app (SwiftUI and AppKit) on top of a Rust cleaning engine.

```
core/                         Rust crate `spacey-core`: scan rules, scanner, deletion, state.json
  -> core/target/universal/libspacey_core.a   (scripts/build-core.sh, arm64 + x86_64)
Sources/CSpaceyCore/          C header spacey_core.h: the contract between Rust and Swift
Sources/SpaceyKit/            Swift models, CleanerBackend protocol, RustBackend, MockBackend, licensing
Sources/Spacey/               The app: windows, views, themes, updater (Sparkle)
scripts/                      build-core.sh, bundle.sh, release.sh, release-local.sh
```

## The Rust–Swift boundary

`Sources/CSpaceyCore/include/spacey_core.h` documents every function. Calls block and return a
JSON envelope (`{"ok": ...}` or `{"error": "..."}`) that the caller frees with
`spacey_string_free`. Progress arrives through a C callback. `RustBackend` wraps this in
`async` Swift and decodes with `.convertFromSnakeCase`.

If `libspacey_core.a` has not been built, `Package.swift` compiles `Sources/CSpaceyCore/stub.c`
instead, so the app still builds and runs against sample data.

## Free and supporter builds

There is one build. It is fully usable for free. A $5 supporter licence (sold through Lemon
Squeezy) removes the "Support Spacey" nudge. See `Sources/SpaceyKit/Licensing/`.
