# Changelog

All notable changes to Spacey are listed here. Versions follow [Semantic Versioning](https://semver.org).

## [0.2.0] - 2026-12-08

Spacey is now a native Mac app, rebuilt from scratch in SwiftUI on a Rust cleaning engine. It is now called **Spacey: Cleaner for Mac**.

### Changed
- A new, very minimal design that follows macOS: light and dark, your accent colour, and Liquid Glass on macOS 26.
- A new icon: the orb, which takes on your accent colour in the Dock while Spacey runs.
- One universal app for Apple silicon and Intel Macs.
- Signed with a Developer ID and notarized by Apple, so it opens without the "Open Anyway" step.
- Updates come through Sparkle: Spacey checks once a day, or choose **Spacey → Check for Updates…**.
- Install with Homebrew: `brew install --cask rakshit087/tap/spacey`.

### Kept
- The same careful cleaning rules, the review-before-delete flow, the built-in protections and your whitelist at `~/.config/spacey/whitelist`.
- Your cleanup history and total space reclaimed carry over from 0.1.

### Removed
- Windows and Linux builds. Spacey is Mac only from this version. Windows installs of 0.1 keep working but get no more updates.

Spacey 0.1 on a Mac updates itself to this version.

## [0.1.1] - 2026-08-21

The last version of the original app, built with Tauri for macOS, Windows and Linux.

## [0.1.0] - 2026-08-12

The first public release.

[0.2.0]: https://github.com/rakshit087/spacey/compare/v0.1.1...v0.2.0
[0.1.1]: https://github.com/rakshit087/spacey/compare/v0.1.0...v0.1.1
[0.1.0]: https://github.com/rakshit087/spacey/releases/tag/v0.1.0
