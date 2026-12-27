# PitBull4 Architecture Guide (WoW Forever / Camelot)

Target client: **WoW Forever 1.60.1 build 71619** (`Interface: 16001` / `WOW_PROJECT_CAMELOT` = 18), with Midnight-style secret-value protections and modern `C_*` APIs layered over upstream PitBull4.

---

## 1. Load Order & Custom Forever/Midnight Files

`PitBull4.toc` loads three XML manifests in order:

1. `libs.xml`
   - **`Compat.lua`** *(custom Forever/Midnight layer)* — loaded **first** before any library so all downstream code can use `namespace.Compat`.
   - `Libs\LibStub\LibStub.lua`, `CallbackHandler-1.0`, `AceAddon-3.0`, `AceGUI-3.0`, `AceConfig-3.0`, `AceDB-3.0`, `AceDBOptions-3.0`, `AceLocale-3.0`, `AceEvent-3.0`, `AceTimer-3.0`, `AceHook-3.0`, `LibSharedMedia-3.0`, `AceGUI-3.0-SharedMediaWidgets`, `SimpleSticky.lua`, `LibDataBroker-1.1`, `LibDBIcon-1.0`, `LibUnitEvent-1.0`, `LibDeflate`, `LibSerialize`.
   - **`SpecProfiles.lua`** *(custom Forever/Midnight layer)* — loaded at the end of `libs.xml` (replaces `LibDualSpec-1.0` while preserving its `"LibDualSpec-1.0"` AceDB namespace).
2. `load.xml`
   - `Localization\load.xml`
   - `Templates.xml`
   - `Utils.lua`
   - `Main.lua`
   - `ModuleHandling\load.xml` (`Module.lua`, `BarModules.lua`, `CustomModule.lua`, `CustomTextModule.lua`, `FaderModule.lua`, `IndicatorModule.lua`, `TextProviderModule.lua`)
   - `UnitFrame.lua`
   - `GroupHeader.lua`
   - `UnitFrameLayout.lua`
   - `Controls\load.xml` (`Controls.lua`, `BetterStatusBar.lua`, `Icon.lua`)
   - `Options\load.xml` (`NativeControls.lua`, `Options.lua`, `General.lua`, `ConfigMode.lua`, `LayoutEditor.lua`, `LayoutEditor\*.lua`, `Units.lua`, `Modules.lua`, `Colors.lua`, `Share.lua`)
3. **`modules_Camelot.xml`** *(custom Forever/Camelot manifest)*
   - Loads active modules statically into the main addon (instead of Load-on-Demand `PitBull4_*` sub-addons). Loads `Modules\Aura\load_Classic.xml` for Aura.

### Custom Forever/Midnight Files vs Upstream PitBull4
- `Compat.lua` — client detection, secret-value predicates, `C_*`/legacy API adapters.
- `SpecProfiles.lua` — specialization-based profile switcher (`namespace.SpecProfiles`).
- `modules_Camelot.xml` — curated module manifest for Forever (TOC `16001`).
- `Docs/ARCHITECTURE.md` & `Docs/MODULES.md` — architecture and module reference docs (excluded from `sync_to_wow.sh`).
- Upstream files modified for Forever/Midnight: `Utils.lua`, `Main.lua`, `UnitFrame.lua`, `GroupHeader.lua`, `Controls/BetterStatusBar.lua`, `ModuleHandling/BarModules.lua`, `Modules/Aura/*`, `Modules/LuaTexts/*`, and several bar/fader/indicator modules.

---

## 2. Core Files & Key APIs

### `Compat.lua` (`namespace.Compat`, `PitBull4.Compat`)
Loaded first in `libs.xml`. Never mutates Blizzard global tables; captures local references to native/legacy functions at load time.
- **Client detection**: `IsRetail`, `IsEra`, `IsTBC`, `IsWrath`, `IsCata`, `IsMists`, `IsForever` (`WOW_PROJECT_CAMELOT or 18`), `IsClassic`, `Client` (`"camelot"`, `"mainline"`, etc.), `ExpansionLevel` (`Compat.GetExpansionLevel()` returns `LE_EXPANSION_CLASSIC or 0` for `IsForever`/`IsEra`), `UsesSpecializations`, `ExpansionAtLeast(level)`, `ExpansionAtMost(level)`.
- **Secret-value & restriction helpers**: `IsValueAccessible(value)`, `IsTableAccessible(tbl)`, `ScrubValue(value)`, `GetRestrictionState`, `HasRestrictionState`, `GetReverseCurve()`.
- **Event & API wrappers**: `IsEventValid(event)`, `RegisterOptionalEvent(module, event, method)`, `Compat.AddOns.*` (`C_AddOns` + fallbacks), `Compat.Spell.*` (`C_Spell` / `C_SpellBook` + legacy fallbacks), `Compat.Reputation.*`, `Compat.PvP.*`, `Compat.GetSpecialization`, `Compat.GetActiveSpecGroup`, `Compat.GetClientInfo()`.

### `Utils.lua` (`PitBull4.Utils`)
- **Secret-safe coercions**: `IsValueAccessible`, `SafeValue`, `SafeString`, `SafeGUID` (alias of `SafeString`), `SafeEqual`, `SafeNumber(value, default)`, `SafeBoolean(value, default)`, `SafeTableGet(t, key)`, `SafeTableSet(t, key, value)`.
- **Protected unit identity**:
  - `IsUnitIdentitySecret(unit)` — wraps `C_Secrets.ShouldUnitIdentityBeSecret`.
  - `FrameHasUnit(frame)` — `true` if `frame.unit_identity_token ~= nil` or `SafeGUID(frame.guid) ~= nil`.
  - `GetFrameUnitIdentity(frame)` — returns `SafeGUID(frame.guid)` or `SafeString(frame.unit_identity_token)` for internal cache invalidation only (never pass synthetic tokens to Blizzard APIs).
- **Unit & layout helpers**: `GetBestUnitID(unit)`, `IsSingletonUnitID(unit)`, `IsValidClassification(unit)`, `IsWackyUnitGroup(classification)`, `GetLocalizedClassification(classification)`, `ConvertMethodToFunction(namespace, func_name)`, `GetMobIDFromGuid(guid)`, `BetterUnitClassification(unit)`, `deep_copy(data)`, `GetRelativeFrame(relative_to)` (prefixes: `0` = `UIParent`, `S` = singleton, `g` = group header, `f` = first unit in group, `~` = custom global frame).

### `Main.lua` (`PitBull4`)
AceAddon (`AceEvent-3.0`, `AceTimer-3.0`) owning:
- **DB & lifecycle**: `CURRENT_CONFIG_VERSION = 8`, `check_config_version(sv)` migrations, `AceDB-3.0:New("PitBull4DB", DATABASE_DEFAULTS, "Default")`, `OnInitialize()`, `OnEnable()`, `OnProfileChanged()`.
- **Frame registries & iterators**: `all_frames`, `all_frames_list`, `wacky_frames`, `non_wacky_frames`, `singleton_frames`, `member_frames`, `all_headers`, `unit_id_to_frames`, `unit_id_to_frames_with_wacky`, `classification_to_frames`, `unit_group_to_headers`, `super_unit_group_to_headers`, `name_to_header`, `unit_id_to_guid`, `guid_to_unit_ids`, `frames_to_anchor`. Iterators: `IterateFrames`, `IterateWackyFrames`, `IterateNonWackyFrames`, `IterateSingletonFrames`, `IterateMemberFrames`, `IterateFramesForUnitID`, `IterateFramesForUnitIDs`, `IterateFramesForClassification`, `IterateFramesForLayout`, `IterateFramesForGUID`, `IterateFramesForGUIDs`, `IterateFramesForName`, `IterateHeaders`, `IterateHeadersForUnitGroup`, `IterateHeadersForSuperUnitGroup`, `IterateHeadersForName`, `IterateHeadersForLayout`.
- **Table pooling**: `PitBull4.new()` / `PitBull4.del(t)` (weak-keyed cache).
- **Combat deferral**: `PitBull4:RunOnLeaveCombat(func, ...)` and `PitBull4:OutOfCombatWrapper(func)` queue protected calls during `PLAYER_REGEN_DISABLED` and flush on `PLAYER_REGEN_ENABLED`.
- **Group state driver**: `PitBull4.StateHeader` (`SecureHandlerBaseTemplate`) driven by `RegisterAttributeDriver(StateHeader, "state-group", ...)` for `solo`, `party`, `raid`, `raid10`..`raid40`, plus `config_mode` / `forced_state`.
- **GUID & wacky polling**: `CheckGUIDForUnitID(unit, is_pet)`, 15s `refresh_all_guids` timer, `timerFrame` `OnUpdate` cycling `wacky_frames` every `0.15 / num_wacky_frames` seconds, and `anchor_timer` (0.2s) for deferred `~` custom anchors.
- **Restriction tracking**: `RefreshRestrictedState()`, `HasRestrictedUnitData()`, `ADDON_RESTRICTION_STATE_CHANGED`.
- **Legacy LoD blacklisting**: `LoadModules()` disables external `PitBull4_*` addons in `blacklist` so they do not conflict with statically loaded `modules_Camelot.xml` modules.

### `SpecProfiles.lua` (`namespace.SpecProfiles`)
- `SpecProfiles.Attach(addon, database)` attaches a `Controller` to `PitBull4.db` using the `"LibDualSpec-1.0"` namespace (`store.char`).
- Listens to `PLAYER_ENTERING_WORLD`, `PLAYER_REGEN_ENABLED`, `PLAYER_SPECIALIZATION_CHANGED` (or `ACTIVE_TALENT_GROUP_CHANGED`), `PLAYER_LEVEL_CHANGED`, and `AceDB` callbacks `OnDatabaseReset` / `OnProfileDeleted`.
- Defers profile switches in combat (`self.pending = true`, applied on `PLAYER_REGEN_ENABLED`).
- `Controller:EnhanceOptions(options)` injects `"Enable spec profiles"` and per-spec profile dropdowns into AceDBOptions.

### `Controls/Controls.lua`, `Icon.lua`, `BetterStatusBar.lua`
- `Controls.lua`: Object pool (`cache[kind]`) with `MakeFrame`, `MakeTexture`, `MakeAnimatedTexture`, `MakeAnimation`, `MakeAlpha`, `MakeFontString`, `MakePlayerModel`, `MakeDressUpModel`, `MakeCooldown`, `MakeButton`, and `MakeNewControlType(name, frameType, onCreate, onRetrieve, onDelete, inheritTemplate)`. Every control gets `control:Delete()` to reset and return to pool.
- `BetterStatusBar.lua`:
  - **`BetterStatusBar`** (`Button`-based): Custom 3-segment texture bar (`fg`, `extra`, `extra2`, `bg`) with `SetValue`, `SetExtraValue`, `SetExtra2Value`, `SetOrientation`, `SetReverse`, `SetDeficit`, `SetAnimated`, `SetFade`, `SetAtlas`, `SetIcon`. Used when values are public numbers.
  - **`LiveStatusBar`** (`StatusBar`-based): Dual-path wrapper for Midnight/Forever secret values. Holds an internal `public_bar` (`BetterStatusBar`) and native `StatusBar` textures (`barTexture`, `native_bg`). `SetRawValue(current, maximum)` checks `IsValueAccessible(current)` and `IsValueAccessible(maximum)`:
    - **Public numbers**: hides native textures, shows `public_bar`, uses full `BetterStatusBar` animations/fades/geometry.
    - **Opaque/secret values**: disables `public_bar` animations and hides `public_bar`, enables native `barTexture`/`native_bg`, and feeds raw values directly to `__native_SetMinMaxValues` / `__native_SetValue` (with `StatusBarInterpolation` and optional `module:GetNativeValue(frame, deficit)`).

---

## 3. Secret Values & Compat Layer Rules

WoW Forever / Midnight can return **secret values** (tainted/opaque values whose inspection, arithmetic, indexing, or boolean branching throws Lua errors) for unit identities, health, power, casts, and auras.

### Core Rules
1. **Check accessibility before inspecting**:
   - Use `PitBull4.Compat.IsValueAccessible(val)` / `PitBull4.Utils.IsValueAccessible(val)` (`canaccessvalue` / `not issecretvalue`).
   - Use `PitBull4.Compat.IsTableAccessible(tbl)` (`canaccesstable` / `pcall(issecrettable, tbl)`).
2. **Coerce with `PitBull4.Utils.Safe*` helpers**:
   - `SafeValue`, `SafeString`, `SafeGUID`, `SafeNumber(v, default)`, `SafeBoolean(v, default)`, `SafeEqual(a, b)`, `SafeTableGet(t, k)`, `SafeTableSet(t, k, v)`.
   - `Compat.ScrubValue(v)` uses `scrubsecretvalues` / `scrub` after checking `IsValueAccessible`.
3. **Avoid hot-path `pcall` closures**:
   - Never allocate anonymous closures (`pcall(function() ... end)`) inside `OnUpdate`, `UpdateFrame`, aura loops, or `LuaTexts` updates.
   - Instead, pass a pre-defined function and arguments to `pcall(fn, arg1, ...)` (e.g., `Utils.lua` defines module-level `table_get`/`table_set`, `Aura/Update.lua` uses `pcall(texture.SetTexture, texture, ...)`, `LuaTexts.lua` uses `safe_unit_flag(func, unit)`).
4. **Protected unit identity (`UpdateProtectedUnit`)**:
   - When `UnitGUID(unit)` is inaccessible, `CheckGUIDForUnitID` clears the public GUID mapping and calls `frame:UpdateProtectedUnit(true)`, which sets `frame.guid = nil` and assigns a synthetic `frame.unit_identity_token` (`"PitBull4:ProtectedUnit:<unit>:<serial>"`).
   - Use `Utils.FrameHasUnit(frame)` instead of `frame.guid ~= nil` to check if a frame represents a live unit.
5. **Native widget sinks for secret numbers**:
   - Bar modules that implement `GetRawValue(frame)` (e.g. `HealthBar`, `PowerBar`) route through `LiveStatusBar:SetRawValue(current, maximum)` so Blizzard's native `StatusBar` renders secret values without addon math.
   - Never compare or sort by secret strings (e.g. `Aura/Update.lua` `aura_sort` intentionally avoids sorting by `aura.name`).

---

## 4. UnitFrame, UnitFrameLayout & GroupHeader Lifecycle

### Singleton Creation & Activation (`UnitFrame.lua`)
1. `PitBull4:MakeSingletonFrame(classification)` (wrapped with `OutOfCombatWrapper`) creates `"PitBull4_Frames_" .. classification` (`SecureUnitButtonTemplate,SecureHandlerBaseTemplate`), hooks `Singleton_OnAttributeChanged` (`state-pb4visibility`, `state-unitexists`, `config_mode`), sets `frame.is_singleton = true`, and calls `PitBull4:ConvertIntoUnitFrame(frame)`.
2. `ConvertIntoUnitFrame(frame)` registers the frame in `all_frames`, `all_frames_list`, `classification_to_frames`, `wacky_frames`/`non_wacky_frames`, `singleton_frames`/`member_frames`, creates `frame.overlay` (`frameLevel + 17`), hooks `UnitFrame__scripts` and `SingletonUnitFrame__scripts` (or `MemberUnitFrame__scripts`), sets `*type1="target"`, `*type2="togglemenu"`, and registers in `_G.ClickCastFrames`.
3. `frame:Activate()` registers `RegisterUnitWatch(self, true)`, `RegisterAttributeDriver(self, "state-pb4visibility", "[petbattle] hide; default")`, and `RefreshSoftTargetDriver()` (if `unit == "target"` and `soft_target_fallback`).
4. `frame:RefreshLayout()` (OOC-wrapped) updates `frame.layout_db`, fires `OnNewLayout` for unseen layouts, updates click-through, calls `RefixSizeAndPosition()` and `UpdateConfigAnchorLine()`, and triggers `frame:Update(true, true)`.

### GroupHeader Lifecycle (`GroupHeader.lua`)
- `PitBull4:MakeGroupHeader(group)` (OOC-wrapped) creates:
  - `PitBull4_Groups_<group>` (`SecureGroupHeaderTemplate`) for party/raid
  - `PitBull4_PetGroups_<group>` (`SecureGroupPetHeaderTemplate`) when `use_pet_header` is set
  - `PitBull4_EnemyGroups_<group>` (`SecureFrameTemplate`) for `boss` / `arena` (managed manually via `ConfigureChildren()`, `header_OnEvent`, `frame_OnEvent`, `frame_OnAttributeChanged`, and `frame_OnUpdate` for `*target` suffixes)
- `ConvertIntoGroupHeader(header)` registers in `all_headers` and `name_to_header`, attaches `initialConfigFunction` (for `group_based` headers, calling `header:InitialConfigFunction()` to run `ConvertIntoUnitFrame`), and calls `RefreshGroup(true)`.
- `UpdateShownState()` adds/removes the header from `PitBull4.StateHeader`.
- `ForceShow()` / `ApplyConfigModeState()` pre-creates member buttons (`ForceUnitFrameCreation`) and populates fake/real units in config mode.

### Update & Layout Flow (`UnitFrame.lua` & `UnitFrameLayout.lua`)
1. **Trigger**: `UNIT_*` / `PLAYER_*` events -> `CheckGUIDForUnitID(unit)` -> `frame:UpdateGUID(guid, update)` -> `frame:Update(same_guid, update_layout)`.
2. **Empty frame**: If `not FrameHasUnit(self) and not self.force_show`, clears `self.populated` and calls `module:Clear(self)` on all enabled modules.
3. **Module update order** (`MODULE_UPDATE_ORDER` in `UnitFrame.lua`):
   1. `"bar"`
   2. `"bar_provider"`
   3. `"indicator"`
   4. `"text_provider"`
   5. `"custom_text"`
   6. `"custom"`
   7. `"fader"`
   Each enabled module's `module:Update(self, true, same_guid)` returns `changed` (whether layout geometry changed).
4. **Layout pass** (`UnitFrame:UpdateLayout(should_update_texts)` in `UnitFrameLayout.lua`):
   - `update_bar_layout(self)`: collects `bar`, `bar_provider`, and side-docked `indicator` elements; splits into `center`, `left`, `right` (swapping left/right if `horizontal_mirror`); computes width/height points (`CENTER_WIDTH_POINTS = 10`); anchors bars and applies `SetOrientation`, `SetReverse`, `SetDeficit`.
   - If `should_update_texts`, calls `module:Update(self, true, true)` for `text_provider` and `custom_text` modules.
   - `update_indicator_and_text_layout(self)`: groups non-bar indicators and texts by `(attach_frame, location)`, applies mirror transformations, scales indicators/fonts (`scale_cache`), anchors via `position_indicator_on_root` / `position_indicator_on_bar` and `position_next_indicator_*`, and clamps overlapping texts via `position_overlapping_texts` (priority: center > right > left).

---

## 5. `ModuleHandling/` Base Classes

`ModuleHandling/Module.lua` sets `Module` as AceAddon's default module prototype with libraries `"AceEvent-3.0"`, `"LibUnitEvent-1.0"`, `"AceTimer-3.0"`.

- **Registration & DB**: `PitBull4:NewModuleType(name, defaults, update_texts)` registers a module type. Modules call `SetModuleType(type)`, `SetName(name)`, `SetDescription(desc)`, and `SetDefaults(layout_defaults, global_defaults)`, which registers an AceDB namespace (`PitBull4.db:RegisterNamespace(module.id, ...)`).
- **Dispatch**: `Module:Update(frame, return_changed, same_guid)` calls `ClearFrame(frame)` if disabled in layout or unit missing, else `UpdateFrame(frame, same_guid)`. Helpers: `UpdateForUnitID`, `UpdateForGUID`, `UpdateForClassification`, `UpdateAll`, `UpdateNonWacky`, `AddFrameScriptHook`, `RemoveFrameScriptHook`.

| Module Type | File | Control / Ownership | `OnHide` Behavior | Triggers `UpdateLayout` |
|---|---|---|---|---|
| `bar` | `BarModules.lua` | `frame[id]` (`LiveStatusBar` if `GetRawValue` returns non-nil, else `BetterStatusBar`) | Hides control | Yes (`update_texts = true`) |
| `bar_provider` | `BarModules.lua` | `frame[id][name]` & `frame[id..";"..name]` (`BetterStatusBar`) | Hides all bars | Yes (`update_texts = true`) |
| `indicator` | `IndicatorModule.lua` | `frame[id]` (`Icon` at `frameLevel + 13`) | Hides control | No (`update_texts = false`) |
| `text_provider` | `TextProviderModule.lua` | `frame[id][name]` & `frame[id..";"..name]` (`FontString` on `frame.overlay`) | Maps to `ClearFrame` | No (`update_texts = false`) |
| `fader` | `FaderModule.lua` | Centralized `module_to_frame_to_opacity` / `priority` + `timerFrame` smoother | No-op | No (`return false`) |
| `custom` | `CustomModule.lua` | Module-managed (e.g., `Aura`, `Border`, `Background`, `Highlight`) | No-op (overridable) | Module returns `bool` |
| `custom_text` | `CustomTextModule.lua` | Module-managed `FontString` with `GetFont(frame)` helper | No-op (overridable) | Module returns `bool` |

---

## 6. Deep Dives

### Aura (`Modules/Aura/`)
Loaded via `Modules/Aura/load_Classic.xml`. Module type: `"custom"`.
- **Native 12.1 / Forever `AuraContainer` Backend (`AuraContainer.lua`)**:
  - `UsesAuraContainer()` loads `Blizzard_AuraContainer` on demand and probes `CreateFrame("AuraContainer", nil, parent, "CustomAuraContainerTemplate")`.
  - When active on live frames (`not frame.force_show`), `UpdateFrame` clears legacy aura controls and drives lazy per-frame `aura_buff_container` / `aura_debuff_container` widgets managed natively by the C++ engine in combat (avoiding `DenyTaintedAccessWhenAurasAreSecret` on `C_UnitAuras.*` while `C_Secrets.ShouldAurasBeSecret()` is true).
  - Maps PitBull4 layout settings (mirroring, anchors/sides, growth axis/direction, wrapping, spacing, `size_to_fit`, `my_size`/`size`, caps, sorting, cooldowns, `C_StringUtil.CreateNumericRuleFormatter` duration text, application count, `PreserveAsset` dispel borders, tooltips, right-click cancel, and `AddItemEnchantment`) onto add-only `"my"` (`PLAYER`) and `"other"` (`!PLAYER`) groups.
  - Uses weak tables for container/button state, defers post-init restyles while auras are secret until `PLAYER_REGEN_ENABLED` / zone / encounter lift, refreshes dynamic units (`target`, `focus`, `pet`, `boss*`) via `UpdateAllAuras()`, and falls back to the legacy sample path when `frame.force_show` (Config Mode) is enabled.
- **Centralized helpers in `Aura.lua`**:
  - `GetAccessibleAuraDataByIndex(unit, index, filter)` and `GetAccessibleAuraDataByAuraInstanceID(unit, aura_instance_id)`: wrap `C_UnitAuras` calls in `pcall` and skip only inaccessible tables (breaking on `nil`).
  - `NormalizeAuraEntry(entry, index, set_consolidate, unit, is_buff)`: coerces accessible fields with `Safe*` helpers while preserving raw `icon` / `raw_auraInstanceID` and per-field secret flags (`is_secret`, `is_applications_secret`, `is_duration_secret`, `is_dispel_secret`) and resolving ownership via `MatchesInstanceFilter` (`C_UnitAuras.IsAuraFilteredOutByInstanceID`).
  - `SafeDispelName(value)`, `IsAuraMine(entry)`, and cached `ColorCurve`-backed `GetAuraDispelColorObject`.
- **Legacy Update, Sorting & Config Mode (`Update.lua`)**:
  - Used for `frame.force_show` (sample auras) and clients without `Blizzard_AuraContainer`.
  - `get_aura_list` scans `HELPFUL`/`HARMFUL`, normalizes entries, feeds `HighlightFilter` if `db.highlight`, and filters via `PitBull4_Aura:FilterEntry`.
  - `set_safe_aura_texture` wraps `SetTexture` in `pcall` with `C_Spell.GetSpellTexture` and sample-icon fallbacks; `set_aura` also supports secret-field sinks (`GetAuraDuration` + `SetCooldownFromDurationObject`, `GetAuraApplicationDisplayCount`, `GetAuraDispelColorObject`).
  - `aura_sort` sorts by weapon enchant slot -> `is_aura_mine` -> dispel type (dispellable first) -> real vs sample -> `spellId` -> `auraInstanceID` -> `index` (explicitly avoids `aura.name` comparison).
  - `Aura.lua`'s `timerFrame` ticks every 0.2s for `OnUpdate` (weapon enchants / timed updates) and manages `UpdateCooldownTexts`.
- **Filters (`Filter.lua`, `FilterTypes.lua`, `FilterEditor.lua`)**:
  - Class dispel/purge capabilities (`can_dispel`, `can_purge`) rescanned on `PLAYER_TALENT_UPDATE` / `SPELLS_CHANGED`.
  - Built-in and user-composed filters evaluated via `filter_types[filter.filter_type].filter_func`.
- **Highlights (`Highlight.lua`)**:
  - `HighlightFilterStart()`, `HighlightFilterIterator()` (for frames not displaying auras), `HighlightFilter()`, and `SetHighlight()` (renders `frame.aura_highlight` texture on `frame.overlay` in `"normal"`, `"border"`, or `"thinborder"` style using `ADD` blend).
- **Controls & Skinning (`Controls.lua`, `Layout.lua`, `Skin.lua`)**:
  - `MakeNewControlType("Aura", "Button", ...)` with Masque (`masque_group`) support, tooltip `OnUpdate` that re-locates moved/secret auras by `auraInstanceID` or `spellId`, and right-click buff cancellation out of combat.

### LuaTexts (`Modules/LuaTexts/`)
Module type: `"text_provider"` (with `"AceHook-3.0"`).
- **Compilation & Execution (`LuaTexts.lua`)**:
  - `AddFontString` registers events from `db.events` in `event_cache` (skipping `protected_events`) and calls `update_text(font_string, event)`.
  - `update_text` compiles `return function(unit) <code> end` via `loadstring`, caches in `func_cache[code]`, binds `setfenv(func, ScriptEnv)`, sets `ScriptEnv.font_string` and `ScriptEnv.event`, executes `pcall(func, unit)`, and applies `set_text` (`SetFormattedText` via `pcall`), `set_font`, `set_alpha`, and `SetWordWrap`.
  - `timerframe` `OnUpdate` drives fast predicted power/health updates (`power_cache`, `hp_cache`), `fix_cast_data()`, 1s `update_timers()` (AFK/DND/Offline/Dead durations), and `to_update` scheduled refreshes (`UpdateIn(seconds)`).
- **Secret-Value Handling**:
  - `LuaTexts.lua` uses `SafeGUID`, `SafeString`, `SafeBoolean`, `SafeEqual`, `SafeNumber`, `safe_unit_flag`, `safe_cast_time_seconds`, `safe_interruptible`, `safe_cast_id_equal`, `safe_guid_equal`.
  - `frame_matches_cast_key(frame, cast_key)` matches `frame.best_unit` or `frame.unit` directly rather than calling `UnitIsUnit` (which can return protected booleans on compound units like `targettarget`).
  - `ScriptEnv.lua` (`setmetatable({}, {__index = _G})`) wraps `UnitHealth`, `UnitHealthMax`, `UnitPower`, `UnitPowerMax`, `UnitPowerType`, `UnitGUID`, `UnitIsGhost`, `ShowBossFrameWhenUninteractable` with `SafeNumber` / `SafeBoolean` / `SafeGUID` / `SafeEqual` so user scripts receive clean numbers/booleans/strings.

### Options, LayoutEditor, AceDB & SpecProfiles (`Options/`)
- **`Options/Options.lua`**:
  - Registers `"PitBull4_Bliz"` in Blizzard options and slash commands (`/PitBull4`, `/PB4`, `/PB`, etc.).
  - `OpenConfig()` lazily builds the `"PitBull4"` AceConfig-3.0 table (`general`, `layout_editor`, `units`, `groups`, `modules`, `colors`, `profile` with `AceDBOptions-3.0` + `Share.lua` import/export) and wraps it with `namespace.NativeOptionsControls.PrepareOptions(options)`.
  - Calls `PitBull4.SpecProfiles:EnhanceOptions(options.args.profile.args.profile)` to add spec-profile controls.
  - `HandleModuleLoad(module)` dynamically wires newly loaded modules into `Modules`, `Colors`, and `LayoutEditor`.
- **`Options/LayoutEditor.lua` & `Options/LayoutEditor/*.lua`**:
  - Tracks `CURRENT_LAYOUT` (default `L["Normal"]`), exposing `GetLayoutDB(module)`, `UpdateFrames()`, `RefreshFrameLayouts()`, `GetCurrentLayout()`, `SetCurrentLayout(layout)`, and `Module:SetLayoutOptionsFunction(func)`.
  - Sub-tabs: `General.lua` (size, scale, strata/level, delete layout), `Bars.lua` (default bar texture, spacing/padding, per-bar & `bar_provider` options), `Indicators.lua` (root/bar/indicator attachment locations & per-indicator options), `Texts.lua` (`text_provider` & `custom_text` editor), `Faders.lua` (opacity min/max/smooth & per-fader options), `Other.lua` (`custom` modules such as `Aura`, `Border`, `Background`, `Highlight`).
- **AceDB + SpecProfiles**:
  - Core profile data lives in `PitBull4DB` (`AceDB-3.0`), with each module registering its own namespace (`module.db = pb4_db:RegisterNamespace(module.id, ...)`).
  - `SpecProfiles` registers the `"LibDualSpec-1.0"` namespace on `PitBull4DB` (`store.char`) and calls `db:SetProfile(profile)` on spec/talent changes (or defers until `PLAYER_REGEN_ENABLED` if in combat).
