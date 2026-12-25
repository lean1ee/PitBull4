# PitBull4 — Agent Guide (WoW Forever / TOC 16001)

Fork of PitBull4 (`forever-v1` branch) ported for **WoW Forever** (`Wow.exe` `1.60.1.71619`, `Interface: 16001`, `WOW_PROJECT_CAMELOT or 18`, Midnight `12.0.x`-compatible APIs).

## Custom Forever / Midnight Layers vs Upstream PitBull4

- `Compat.lua` — Project detection (`Compat.IsForever`), centralized WoW API shims (`Reputation`, `PvP`, `Spell`, `HasSpecialization`), and secret-value helpers (`IsTableAccessible`, `ScrubValue`).
- `Utils.lua` — Loaded before `Main.lua`; shared utilities and deduplicated `SafeTableGet` / `SafeTableSet` helpers.
- `SpecProfiles.lua` — Specialization-based profile switching adapted for Forever.
- Forever-specific manifests & fixes — `PitBull4.toc` (`16001`), `modules_Camelot.xml`, `Options/` (`NativeControls`), hot-path closure elimination (no per-call `pcall(function() ... end)`), `Modules/Totems/Totems.lua` `OnUpdate` optimization, centralized `Modules/Aura/Aura.lua` helpers, and `DogTagTexts` removal.
- `../sync_to_wow.sh` — Validates Lua syntax with `luajit -bl` (excluding `Libs/`, `Tests/`, `Docs/`) and syncs `PitBull4/` to the WoW `AddOns` folder via `rsync --delete` (excluding `Docs`, `Tests`, `AGENTS.md`, git/meta files).

## Key Constraints

- **Secret Values & Compat:** Route WoW API shims and secret-value guards through `Compat.lua` and `Utils.lua`; avoid allocating closures in hot paths (`OnUpdate`, bar/fader/highlight updates).
- **SavedVariables:** **NEVER** edit or overwrite WoW `SavedVariables` (`PitBull4.lua`) while `Wow.exe` is running (`pgrep -fa '[W]ow\.exe'`); the client overwrites them on exit.
- **Verify & Sync:** After every edit in `PitBull4/`, run `/mnt/ssd_2/projects/wowPitBull/sync_to_wow.sh` to check Lua syntax and sync to the game, then test in-game with `/reload`.
- **Libs:** `PitBull4/Libs/` is gitignored and managed locally; do not commit third-party libraries.

## Maintenance Rule & Docs

- **Mandatory:** Future agents **MUST** update `Docs/ARCHITECTURE.md` and `Docs/MODULES.md` whenever changing file structure, core APIs, or module statuses in `modules_Camelot.xml`.
- [Docs/ARCHITECTURE.md](Docs/ARCHITECTURE.md) — Load order, core APIs, Compat/secret-value rules, `UnitFrame`/`GroupHeader` lifecycle, `ModuleHandling/`, `Aura`, `LuaTexts`, and `Options`.
- [Docs/MODULES.md](Docs/MODULES.md) — Complete catalog of all `Modules/` directories and their active/commented status in `modules_Camelot.xml`.
- [Docs/STANDARDS.md](Docs/STANDARDS.md) — Engineering checklist for secret values, combat lockdown/taint, raid/PvP performance, and code style.
- [../PROJECT_HANDOFF.md](../PROJECT_HANDOFF.md) — Game/SavedVariables paths, commit history, and port workflow.
