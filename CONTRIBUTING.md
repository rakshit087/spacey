# Contributing to Spacey

Thanks for helping. Bug reports, ideas and pull requests are all welcome.

## Layout

- `core/`: the Rust cleaning engine (crate `spacey-core`): scan rules, scanning, deletion and the saved history.
- `Sources/CSpaceyCore`: the C header `spacey_core.h`, the contract between Rust and Swift.
- `Sources/SpaceyKit`: Swift models and the `CleanerBackend` protocol, with `RustBackend` and a `MockBackend`.
- `Sources/Spacey`: the SwiftUI app (window, screens, settings, updater).
- `Tests/`: unit tests, no real files are deleted.
- `scripts/`: build, bundle and release scripts.

See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) for how the parts fit together.

## Build and run

Needs Xcode 26 or later and Rust (via [rustup](https://rustup.rs)).

```bash
scripts/build-core.sh   # the Rust core; needs rustup (https://rustup.rs)
swift build
swift test
scripts/bundle.sh && open build/Spacey.app
```

Every build links the Rust library (`core/target/universal/libspacey_core.a`), so run `scripts/build-core.sh` first and again after changing `core/`. To work on the UI with sample data instead of a real scan, launch with `SPACEY_MOCK=1`.

Dev loop that rebuilds and relaunches on every change under `Sources/` or `core/`:

```bash
scripts/dev.sh
```

## Changing what Spacey cleans

Be conservative. Only add paths that apps recreate on their own, and never anything that holds the user's own data. Add a test for every new rule, and say in the pull request where the path comes from. Rules adapted from another project need a credit in [ATTRIBUTION.md](ATTRIBUTION.md).

## Pull requests

- Keep a change to one topic. Add or update tests for logic in `core/` and `SpaceyKit`.
- Commit messages follow [Conventional Commits](https://www.conventionalcommits.org/): `fix(core): …`, `feat(app): …`.
- CI checks the Rust code (fmt, clippy, tests), builds the app and runs the tests on every pull request.

## Releases (maintainer)

See [docs/RELEASING.md](docs/RELEASING.md). `DRY_RUN=1 scripts/release.sh` checks the packaging locally without signing.
