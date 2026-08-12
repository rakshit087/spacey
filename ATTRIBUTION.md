# Attribution and Provenance

Spacey is free software distributed under the GNU General Public License, version 3 or later.

## Inspiration

### Mole

The macOS cleaner logic in Spacey is a Rust port and adaptation of ideas and cleanup behavior from:

- **Mole** by **tw93 and contributors**
- Repository: <https://github.com/tw93/Mole>
- License: **GPL-3.0**

Spacey does not present this work as original. The current macOS cleanup engine reimplements Mole-style cleanup behavior in Rust and adapts it to this project's structure, safety checks, reporting model, and GUI flow.

Where practical, source files that contain adapted logic include an in-file attribution header pointing back to Mole.

### BleachBit

BleachBit's cleaner definitions and Windows safety behavior informed Spacey's
conservative Windows cache coverage:

- **BleachBit** by **Andrew Ziem and contributors**
- Repository: <https://github.com/bleachbit/bleachbit>
- License: **GPL-3.0-or-later**
- Revision studied: `8608ac5019b4d8f6cbe8fbb0d32976b96fef18d1`

Spacey uses an independently structured Rust configuration and intentionally
omits destructive categories such as credentials, browser history, Defender
quarantine, and Windows Update cleanup. The derived behavior remains covered
by Spacey's GPL-compatible license.

### FluentCleaner

Spacey's Windows scanner also draws on the two-phase analysis model, environment
path expansion, application process guards, and reparse-point precautions used
by:

- **FluentCleaner** by **A Belim app creation and contributors**
- Repository: <https://github.com/builtbybel/FluentCleaner>
- License: **MIT**
- Revision studied: `26059063fc70303538920950380c9e9afd38b4fa`

Copyright (c) 2026 A Belim app creation. The full MIT license and warranty
disclaimer are available in the upstream repository linked above.
