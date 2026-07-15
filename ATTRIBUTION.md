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

For Linux support, BleachBit is the primary upstream reference we intend to study and may selectively adapt from in the future:

- **BleachBit** by **Andrew Ziem and contributors**
- Repository: <https://github.com/bleachbit/bleachbit>
- License: **GPL-3.0-or-later**

If Spacey later incorporates Linux cleaner definitions or logic derived from BleachBit, those files should retain clear attribution to BleachBit and remain covered by the GPL-compatible licensing already used by this project.
