# PitBull4 Engineering Standards (WoW Forever / TOC 16001)

Actionable engineering checklist for **WoW Forever** (`Interface: 16001`, Patch `12.0.0` Midnight-compatible APIs).

---

## 1. Secret Values (`Compat.lua` & `Utils.lua`)

WoW Forever / Midnight may return opaque **secret values** for unit identities, health, power, casts, and auras. Inspecting, branching on, or performing operations on unverified secret values throws Lua errors or taints execution.

- [ ] **Use `PitBull4.Compat` and `PitBull4.Utils` — never raw globals in `Modules/`:**
  - Accessibility & scrubbing: `Compat.IsValueAccessible(val)`, `Compat.IsTableAccessible(tbl)`, `Compat.ScrubValue(val)` (and `Utils.IsValueAccessible`, `Utils.SafeValue`).
  - Safe coercion & comparison: `Utils.SafeBoolean(val, default)`, `Utils.SafeNumber(val, default)`, `Utils.SafeString(val)`, `Utils.SafeGUID(val)`, `Utils.SafeEqual(a, b)`.
  - Safe table access: `Utils.SafeTableGet(tbl, key)` and `Utils.SafeTableSet(tbl, key, val)`.
  - Unit identity checks: `Utils.FrameHasUnit(frame)`, `Utils.GetFrameUnitIdentity(frame)`, and `Utils.IsUnitIdentitySecret(unit)`.
  - **Never** call raw `_G.issecretvalue`, `_G.canaccessvalue`, `_G.canaccesstable`, or `_G.scrubsecretvalues` directly inside `Modules/`.
- [ ] **No operations on unverified secret values:**
  - Never perform arithmetic (`+`, `-`, `*`, `/`), comparisons (`==`, `<`, `>`), boolean branching, string concatenation/formatting (`..`, `string.format`), or table indexing/keying on values that have not passed `IsValueAccessible` or a `Utils.Safe*` helper.
  - Never sort or compare by secret strings (e.g., `aura.name`).
- [ ] **Prefer native widget sinks for secret numbers:**
  - Route bar modules with secret values through `LiveStatusBar:SetRawValue(current, maximum)` (via `module:GetRawValue(frame)`) so Blizzard's native `StatusBar` renders them without addon math.
  - Use native sinks such as `SetAlpha` and `C_CurveUtil` (e.g., `Compat.GetReverseCurve()`) when mapping or displaying secret values.

---

## 2. Combat Lockdown & Execution Taint

Protected frames and secure headers cannot be modified or re-anchored while in combat lockdown.

- [ ] **Never mutate secure state in combat:**
  - Never call `SetAttribute`, `Show`/`Hide`, `SetPoint`/`ClearAllPoints`, or create/rename secure frames or `SecureGroupHeaderTemplate` / `SecureGroupPetHeaderTemplate` headers while `InCombatLockdown()` is true.
- [ ] **Defer combat-restricted work:**
  - Guard protected mutations with `InCombatLockdown()` + `PitBull4:RunOnLeaveCombat(func, ...)` or wrap methods with `PitBull4:OutOfCombatWrapper(func)`.
- [ ] **Keep `Options/NativeControls.lua` pure primitives:**
  - Build option widgets from plain frames, textures, and font strings only; do not use Blizzard secure or `UICheckButtonTemplate`-style templates that introduce taint or lockdown constraints.

---

## 3. Raid/PvP Performance & Code Style

- [ ] **Zero hot-path closure allocations:**
  - Never allocate anonymous closures (`pcall(function() ... end)`) inside `OnUpdate`, `UpdateFrame`, `LuaTexts`, or aura/bar/fader loops. Use module-level helper functions with `pcall(fn, arg1, ...)` instead.
- [ ] **Avoid redundant widget/layout calls:**
  - Skip `SetFont`, `SetAlpha`, `ClearAllPoints`, and `SetPoint` when the target values or anchors have not changed.
- [ ] **Scope frame iteration to the affected unit:**
  - Prefer unit-scoped iteration (`PitBull4:IterateFramesForUnitID(unit)` / `unit_id_to_frames`) over scanning `all_frames_list` whenever an event carries a `unit` token, and check `Utils.FrameHasUnit(frame)` rather than assuming `frame.guid ~= nil`.
- [ ] **Formatting & linting (`.editorconfig`, `.luacheckrc`):**
  - Follow `.editorconfig`: tabs (`indent_size = 2`), `crlf` line endings for Lua files (`lf` for `.sh`), UTF-8, trim trailing whitespace, final newline.
  - Keep code clean under `.luacheckrc` (`std = "lua51"`) and validate Lua syntax with `../sync_to_wow.sh` (`luajit -bl`) after edits.
- [ ] **Documentation sync:**
  - Keep `Docs/ARCHITECTURE.md`, `Docs/MODULES.md`, and `Docs/STANDARDS.md` in sync whenever changing core APIs, file structure, or module statuses.
