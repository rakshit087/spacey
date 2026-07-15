# Spacey

Spacey is a desktop cache cleaner with a Svelte 5 interface and a Rust/Tauri 2 backend. It previews every candidate before deletion and tracks reclaimed space as plant growth.

> [!CAUTION]
> Spacey deletes files. Treat new cleaner rules as safety-critical: add a dry-run test, keep targets inside an explicit allowed root, and verify them on a disposable user account before release.

## Project layout

```text
.
├── src/                         # Vite/Svelte frontend
│   ├── lib/api/                 # Tauri bridge and browser mock
│   ├── lib/components/          # Svelte UI components
│   ├── lib/domain/              # Framework-independent models
│   ├── lib/scene/               # Canvas renderer
│   ├── styles/                  # Global app styles
│   ├── App.svelte
│   └── main.js
├── src-tauri/                   # Native application boundary
│   ├── capabilities/            # Tauri permissions
│   ├── icons/                   # Bundle icons
│   ├── src/commands.rs          # IPC commands and operation state
│   ├── src/cleaner.rs           # Scan/delete engine
│   ├── src/persist.rs           # Atomic application-state storage
│   ├── src/lib.rs               # Shared Tauri entry point
│   ├── src/main.rs              # Thin desktop entry point
│   └── tauri.conf.json
├── test/                        # Frontend domain tests
├── index.html
├── package.json
└── vite.config.js
```

Generated directories (`dist`, `node_modules`, `src-tauri/gen`, and `src-tauri/target`) are intentionally ignored.

## Development

Requirements:

- Node.js 20.19 or newer
- Current stable Rust with `rustfmt` and `clippy`
- Tauri 2 platform prerequisites

The cleaner currently supports macOS and Linux. Other platforms fail closed and do not scan or delete files.

```bash
npm ci
npm run tauri:dev
```

The frontend can also run with mock cleaner data:

```bash
npm run dev
```

## Validation

```bash
npm run check
```

This runs frontend tests/build, Rust formatting, strict Clippy, and all Rust tests.

## Release

```bash
npm run tauri:build
```

Production distribution still requires platform signing/notarization and destructive integration tests on every supported OS. Do not distribute an unsigned build as production-ready.

## License and provenance

Spacey is licensed under GPL-3.0-or-later. See [ATTRIBUTION.md](./ATTRIBUTION.md) for cleaner-rule provenance.
