# PitBull4 Modules Catalog (WoW Forever / TOC 16001)

Reference catalog of all 53 directories in `PitBull4/Modules/` and their registration in `PitBull4/modules_Camelot.xml`.

---

## 1. Module Registration & Loading (`modules_Camelot.xml`)

- **Manifest**: `PitBull4/PitBull4.toc` (`## Interface: 16001`, `## X-PitBull4-InterfaceStatus: Confirmed Forever 1.60.1 build 71619 (TOC 16001)`) loads `libs.xml`, `load.xml`, and `modules_Camelot.xml`.
- **Loading Mechanism**: `modules_Camelot.xml` includes each active module's `load.xml` (or `load_Classic.xml` for `Aura`), which loads the module's Lua/XML/library files in order.
- **Registration**: Each module registers via `PitBull4:NewModule("<ModuleName>"[, "AceHook-3.0"])` and declares its category via `:SetModuleType("<type>")`:
  - `bar` / `bar_provider`
  - `indicator`
  - `fader`
  - `text_provider` / `custom_text`
  - `custom`
- **Summary of `modules_Camelot.xml` Status (53 directories in `Modules/`)**:
  - **37 active** `<Include>` entries (`Aura` uses `load_Classic.xml` instead of `load.xml`).
  - **11 unique commented-out** `<Include>` entries (plus 1 duplicate commented-out `Modules\CastBar\load.xml` line).
  - **2 excluded via text comments** (no `<Include>` tag): `CastBarLatency` (requires separate restricted-duration validation), `HappinessIcon_Classic` (pending Camelot gameplay validation). Also `DogTagTexts` is noted as distributed separately when `LibDogTag` is present (no directory in `Modules/`).
  - **3 directories omitted** from `modules_Camelot.xml`: `CastBar_Classic`, `Runes`, `SoulShards`.

---

## 2. Complete Module Catalog (53 Directories)

### Bars & Bar Providers (`bar`, `bar_provider`)

| Module Name | Directory | Type | `modules_Camelot.xml` Status | Key Files | Key Dependencies |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `HealthBar` | `Modules/HealthBar/` | `bar` | **Active** (`load.xml`) | `load.xml`, `HealthBar.lua` | `PitBull4.Utils` (`SafeBoolean`, `SafeNumber`), `PitBull4.Compat` (`RegisterOptionalEvent`, `GetReverseCurve`) |
| `PowerBar` | `Modules/PowerBar/` | `bar` | **Active** (`load.xml`) | `load.xml`, `PowerBar.lua` | `PitBull4.Compat` (`IsValueAccessible`, `GetReverseCurve`), `PitBull4.Utils` (`SafeNumber`) |
| `DruidManaBar` | `Modules/AltManaBar/` | `bar` | **Active** (`load.xml`) | `load.xml`, `AltManaBar.lua` | `PitBull4.Compat` (`IsValueAccessible`, `RegisterOptionalEvent`, `GetReverseCurve`), `PitBull4.Utils` (`SafeNumber`) |
| `CastBar` | `Modules/CastBar/` | `bar` | **Active** (`load.xml`; also has a commented duplicate line) | `load.xml`, `CastBar.lua` | `PitBull4.Utils` (`SafeValue`, `SafeGUID`, `SafeString`, `SafeEqual`, `SafeNumber`, `SafeBoolean`), `_G.C_Secrets` |
| `CastBar` (Classic) | `Modules/CastBar_Classic/` | `bar` | **Omitted** (retail/Forever `CastBar` is active) | `load.xml`, `CastBar.lua` | Classic cast bar variant |
| `ExperienceBar` | `Modules/ExperienceBar/` | `bar` | **Active** (`load.xml`) | `load.xml`, `ExperienceBar.lua` | `PitBull4.Compat` (`RegisterOptionalEvent`) |
| `ReputationBar` | `Modules/ReputationBar/` | `bar` | **Active** (`load.xml`) | `load.xml`, `ReputationBar.lua` | `PitBull4.Compat` (`ExpansionAtLeast`, `Reputation`, `RegisterOptionalEvent`) |
| `ThreatBar` | `Modules/ThreatBar/` | `bar` | **Active** (`load.xml`) | `load.xml`, `ThreatBar.lua` | `PitBull4.Utils` (`SafeNumber`, `FrameHasUnit`) |
| `AltPowerBar` | `Modules/AltPowerBar/` | `bar` | **Commented out** | `load.xml`, `AltPowerBar.lua` | Blizzard alternate power bar API |
| `ArtifactPowerBar` | `Modules/ArtifactPowerBar/` | `bar` | **Commented out** | `load.xml`, `ArtifactPowerBar.lua` | Legion Artifact power API |
| `BlankSpace` | `Modules/BlankSpace/` | `bar_provider` | **Active** (`load.xml`) | `load.xml`, `BlankSpace.lua` | `PitBull4.Compat` / `PitBull4.Utils` |

### Indicators (`indicator`)

| Module Name | Directory | Type | `modules_Camelot.xml` Status | Key Files | Key Dependencies |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `CombatIcon` | `Modules/CombatIcon/` | `indicator` | **Active** (`load.xml`) | `load.xml`, `CombatIcon.lua` | Core `PitBull4` |
| `ComboPoints` | `Modules/ComboPoints/` | `indicator` | **Active** (`load.xml`) | `load.xml`, `ComboPoints.lua`, `default.tga` | `PitBull4.Utils` (`SafeBoolean`, `SafeNumber`), `PitBull4.Compat` (`ExpansionAtLeast`), `_G.C_Secrets`, `_G.canaccesstable` |
| `LeaderIcon` | `Modules/LeaderIcon/` | `indicator` | **Active** (`load.xml`) | `load.xml`, `LeaderIcon.lua` | `_G.scrubsecretvalues`, `_G.issecretvalue` |
| `PhaseIcon` | `Modules/PhaseIcon/` | `indicator` | **Active** (`load.xml`) | `load.xml`, `PhaseIcon.lua` | `PitBull4.Utils` (`IsValueAccessible`, `SafeBoolean`) |
| `Portrait` | `Modules/Portrait/` | `indicator` | **Active** (`load.xml`) | `load.xml`, `Portrait.lua` | `PitBull4.Utils` (`SafeGUID`, `SafeString`) |
| `PvPIcon` | `Modules/PvPIcon/` | `indicator` | **Active** (`load.xml`) | `load.xml`, `PvPIcon.lua` | `PitBull4.Compat` (`ExpansionAtLeast`, `PvP.GetHonorRewardInfo`), `PitBull4.Utils` (`IsUnitIdentitySecret`, `SafeBoolean`, `SafeNumber`, `SafeString`, `GetBestUnitID`) |
| `RaidTargetIcon` | `Modules/RaidTargetIcon/` | `indicator` | **Active** (`load.xml`) | `load.xml`, `RaidTargetIcon.lua` | `_G.scrubsecretvalues`, `_G.issecretvalue` |
| `ReadyCheckIcon` | `Modules/ReadyCheckIcon/` | `indicator` | **Active** (`load.xml`) | `load.xml`, `ReadyCheckIcon.lua` | `PitBull4.Utils` (`SafeBoolean`, `SafeString`) |
| `RestIcon` | `Modules/RestIcon/` | `indicator` | **Active** (`load.xml`) | `load.xml`, `RestIcon.lua` | Core `PitBull4` |
| `ResurrectionIcon` | `Modules/ResurrectionIcon/` | `indicator` | **Active** (`load.xml`) | `load.xml`, `ResurrectionIcon.lua` | `PitBull4.Utils` (`SafeBoolean`) |
| `RoleIcon` | `Modules/RoleIcon/` | `indicator` | **Active** (`load.xml`) | `load.xml`, `RoleIcon.lua` | `_G.scrubsecretvalues`, `_G.issecretvalue` |
| `Totems` | `Modules/Totems/` | `indicator` | **Active** (`load.xml`) | `load.xml`, `Totems.lua`, `border.tga` | `LibSharedMedia-3.0`, `PitBull4.Compat` (`Spell`, `ExpansionAtLeast`), `PitBull4.Utils` (`SafeString`, `SafeEqual`, `SafeBoolean`, `SafeNumber`) |
| `VoiceIcon` | `Modules/VoiceIcon/` | `indicator` | **Active** (`load.xml`) | `load.xml`, `VoiceIcon.lua`, `VoiceActivityNotificationPitBull4Template.xml` | Core `PitBull4`, XML frame template |
| `ArcaneCharges` | `Modules/ArcaneCharges/` | `indicator` | **Commented out** | `load.xml`, `ArcaneCharges.lua`, `Controls.lua` | `PitBull4.Compat` (`GetSpecialization`) |
| `BattlePet` | `Modules/BattlePet/` | `indicator` | **Commented out** | `load.xml`, `BattlePet.lua` | Core `PitBull4` |
| `Chi` | `Modules/Chi/` | `indicator` | **Commented out** | `load.xml`, `Chi.lua`, `Controls.lua`, `Chi.tga`, `Shine.tga` | `PitBull4.Compat` (`ExpansionAtMost`, `GetSpecialization`) |
| `Essence` | `Modules/Essence/` | `indicator` | **Commented out** | `load.xml`, `Essence.lua`, `Controls.lua` | Evoker Essence API |
| `HappinessIcon` (Classic) | `Modules/HappinessIcon_Classic/` | `indicator` | **Excluded** (comment: pending Camelot gameplay validation) | `load.xml`, `HappinessIcon.lua` | Classic hunter pet happiness API |
| `HolyPower` | `Modules/HolyPower/` | `indicator` | **Commented out** | `load.xml`, `HolyPower.lua`, `Controls.lua`, `Holy.tga`, `Shine.tga` | Paladin Holy Power API |
| `QuestIcon` | `Modules/QuestIcon/` | `indicator` | **Commented out** | `load.xml`, `QuestIcon.lua` | Core `PitBull4` |
| `Runes` | `Modules/Runes/` | `indicator` | **Omitted** | `load.xml`, `Runes.lua`, `Controls.lua`, `Blood.tga`, `Death.tga`, `Frost.tga`, `Unholy.tga`, `Shine.tga` | Death Knight Runes API |
| `Runes` (Classic) | `Modules/Runes_Classic/` | `indicator` | **Commented out** | `load.xml`, `Runes.lua`, `Controls.lua`, `Blood.tga`, `Death.tga`, `Frost.tga`, `Unholy.tga`, `Shine.tga` | Classic Death Knight Runes API |
| `SoulShards` | `Modules/SoulShards/` | `indicator` | **Omitted** | `load.xml`, `SoulShards.lua`, `Controls.lua`, `Shard.tga`, `Shine.tga` | `PitBull4.Compat` (`GetSpecialization`) |
| `SoulShards` (Classic) | `Modules/SoulShards_Classic/` | `indicator` | **Commented out** | `load.xml`, `SoulShards.lua`, `Controls.lua`, `Shard.tga`, `Shine.tga` | Classic Warlock Soul Shards API |
| `SummonIcon` | `Modules/SummonIcon/` | `indicator` | **Commented out** | `load.xml`, `SummonIcon.lua` | Core `PitBull4` |

### Faders (`fader`)

| Module Name | Directory | Type | `modules_Camelot.xml` Status | Key Files | Key Dependencies |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `CombatFader` | `Modules/CombatFader/` | `fader` | **Active** (`load.xml`) | `load.xml`, `CombatFader.lua` | `PitBull4.Utils` (`IsValueAccessible`, `SafeBoolean`, `SafeNumber`, `SafeString`), `PitBull4.Compat` (`Spell.IsPlayerSpell`) |
| `HostilityFader` | `Modules/HostilityFader/` | `fader` | **Active** (`load.xml`) | `load.xml`, `HostilityFader.lua` | Core `PitBull4` |
| `PhaseFader` | `Modules/PhaseFader/` | `fader` | **Active** (`load.xml`) | `load.xml`, `PhaseFader.lua` | `PitBull4.Utils` (`IsValueAccessible`, `SafeBoolean`) |
| `RangeFader` | `Modules/RangeFader/` | `fader` | **Active** (`load.xml`) | `load.xml`, `RangeFader.lua` | `PitBull4.Compat` (`Spell`, `ExpansionAtLeast`, `ExpansionAtMost`, `IsValueAccessible`), `PitBull4.Utils` (`SafeBoolean`) |

### Texts (`text_provider`, `custom_text`)

| Module Name | Directory | Type | `modules_Camelot.xml` Status | Key Files | Key Dependencies |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `LuaTexts` | `Modules/LuaTexts/` | `text_provider` | **Active** (`load.xml`) | `load.xml`, `LuaTexts.lua`, `ScriptEnv.lua` | `AceHook-3.0`, `AceConfigDialog-3.0`, `PitBull4.Compat` (`Spell`, `ExpansionAtLeast`, `Reputation`), `PitBull4.Utils` (`SafeGUID`, `SafeString`, `SafeBoolean`, `SafeEqual`, `SafeNumber`, `SafeTableGet`, `BetterUnitClassification`, `GetBestUnitID`) |
| `CombatText` | `Modules/CombatText/` | `custom_text` | **Active** (`load.xml`) | `load.xml`, `CombatText.lua` | `PitBull4.Compat` (`IsValueAccessible`) |

*(Note: `DogTagTexts` is referenced in a comment in `modules_Camelot.xml` as distributed separately when `LibDogTag` is present; it has no directory in `Modules/`.)*

### Custom Modules (`custom`)

| Module Name | Directory | Type | `modules_Camelot.xml` Status | Key Files | Key Dependencies |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `Aggro` | `Modules/Aggro/` | `custom` | **Active** (`load.xml`) | `load.xml`, `Aggro.lua` | `AceHook-3.0`, `PitBull4.Utils` (`SafeBoolean`, `SafeNumber`, `SafeGUID`), optional `HealthBar`, `Border`, `Background` |
| `Aura` | `Modules/Aura/` | `custom` | **Active** (`load_Classic.xml` — omits `LibPlayerSpells-1.0` from `load.xml`) | `load_Classic.xml`, `load.xml`, `Aura.lua`, `AuraContainer.lua`, `Controls.lua`, `Filter.lua`, `FilterEditor.lua`, `FilterTypes.lua`, `Highlight.lua`, `Layout.lua`, `Options.lua`, `Skin.lua`, `Update.lua`, `*.tga` | `Blizzard_AuraContainer` (`CustomAuraContainerTemplate`), `PitBull4.Compat` (`AddOns`, `Spell`, `IsValueAccessible`, `IsTableAccessible`, `ScrubValue`, `ExpansionAtLeast`, `ExpansionAtMost`), `PitBull4.Utils` (`SafeBoolean`, `SafeNumber`, `SafeString`, `GetBestUnitID`, `deep_copy`), `Masque` (optional), `LibSharedMedia-3.0` (optional), `C_Secrets`, `C_UnitAuras`, `C_CurveUtil`, `C_StringUtil` |
| `Background` | `Modules/Background/` | `custom` | **Active** (`load.xml`) | `load.xml`, `Background.lua` | `PitBull4.Utils` (`GetFrameUnitIdentity`, `SafeBoolean`, `SafeGUID`) |
| `Border` | `Modules/Border/` | `custom` | **Active** (`load.xml`) | `load.xml`, `Border.lua` | `LibSharedMedia-3.0`, `PitBull4.Utils` (`SafeGUID`, `SafeString`, `BetterUnitClassification`) |
| `HideBlizzard` | `Modules/HideBlizzard/` | `custom` | **Active** (`load.xml`) | `load.xml`, `HideBlizzard.lua` | `PitBull4.Compat` (`ExpansionAtLeast`) |
| `Highlight` | `Modules/Highlight/` | `custom` | **Active** (`load.xml`) | `load.xml`, `Highlight.lua` | `LibSharedMedia-3.0`, `PitBull4.Utils` (`SafeBoolean`) |
| `Sounds` | `Modules/Sounds/` | `custom` | **Active** (`load.xml`) | `load.xml`, `Sounds.lua` | Core `PitBull4` |
| `VisualHeal` | `Modules/VisualHeal/` | `custom` | **Active** (`load.xml`) | `load.xml`, `VisualHeal.lua` | `PitBull4.Compat` (`IsValueAccessible`), `PitBull4.Utils` (`SafeNumber`, `FrameHasUnit`) |
| `CastBarLatency` | `Modules/CastBarLatency/` | `custom` | **Excluded** (text comment: requires separate restricted-duration validation) | `load.xml`, `CastBarLatency.lua` | `CastBar`, `PitBull4.Compat` (`Spell`, `IsValueAccessible`), `PitBull4.Utils` (`SafeNumber`) |
| `EnergySpark` (Classic) | `Modules/EnergySpark_Classic/` | `custom` | **Active** (`load.xml`) | `load.xml`, `EnergySpark.lua` | `C_DurationUtil`, `StatusBar:SetTimerDuration`, `PitBull4.Utils` (`SafeNumber`, `SafeEqual`) |
| `ManaSpark` (Classic) | `Modules/ManaSpark_Classic/` | `custom` | **Active** (`load.xml`) | `load.xml`, `ManaSpark.lua` | `C_DurationUtil`, `StatusBar:SetTimerDuration`, `C_Spell.GetSpellPowerCost`, `PitBull4.Compat` (`IsValueAccessible`, `IsTableAccessible`), `PitBull4.Utils` (`SafeNumber`, `SafeEqual`) |

---

## 3. Forever / Midnight Adaptations in Modules

1. **`Totems` (`Modules/Totems/Totems.lua`)**:
   - **OnUpdate optimization**: `tframe:SetScript("OnUpdate", self.button_scripts.OnUpdate)` is attached only while an active totem has `duration > 0` and is cleared (`SetScript("OnUpdate", nil)`) immediately in `DeactivateTotem`, when `timeleft <= 0` in `OnUpdate`, when `not self.owner`, or on frame cleanup; timer text/pulse updates are throttled via `last_update = 0.75` when not pulsing.
   - **Secret-safe totem wrappers**: `GetSafeTotemInfo`, `SafeTextureValue`, `SetNormalTextureSafe`, and `IsEmptySafeString` wrap `GetTotemInfo` / `GetTotemTimeLeft` in `pcall` and sanitize values with `SafeBoolean`, `SafeString`, `SafeNumber`, and `SafeEqual`.

2. **`Aura` & `Aura/Highlight` (`Modules/Aura/`)**:
   - **Loaded via `load_Classic.xml`**: Includes `AuraContainer.lua` and excludes `Libs\LibPlayerSpells-1.0\lib.xml` (used by `load.xml`).
   - **Native `Blizzard_AuraContainer` backend (`AuraContainer.lua`)**: On WoW Forever (`16001`), where `Wow.exe` enforces `DenyTaintedAccessWhenAurasAreSecret` on `C_UnitAuras.*` in combat, live frames use `CreateFrame("AuraContainer", nil, parent, "CustomAuraContainerTemplate")` with add-only `"my"`/`"other"` groups, deferred post-combat restyling, dynamic unit `UpdateAllAuras()` refreshes, and `AddItemEnchantment` for weapon enchants; `frame.force_show` (Config Mode) hides containers and runs the legacy sample-aura path.
   - **Native dispel highlight (`Highlight.lua`)**: Uses an always-on native `Blizzard_AuraContainer` with per-dispel-type slots and a click-through overlay so dispel highlights work in combat without reading secret aura fields.
   - **Secret-aura fallback & guards (`Aura.lua`, `Update.lua`, `Filter.lua`, `FilterTypes.lua`, `Controls.lua`, `Highlight.lua`)**: `NormalizeAuraEntry` preserves raw `icon`/`raw_auraInstanceID` and per-field secret flags; `Update.lua` avoids sorting by `aura.name`, scrubs `unit`, and supports native duration/count/dispel sinks.

3. **`HealthBar`, `PowerBar`, `BetterStatusBar` & `BarModules` (`Modules/HealthBar/HealthBar.lua`, `Modules/PowerBar/PowerBar.lua`, `Controls/BetterStatusBar.lua`, `ModuleHandling/BarModules.lua`)**:
   - **Restricted data & secret-number avoidance**: Both bars check `PitBull4:HasRestrictedUnitData()` in `GetValue` and resolve non-live states (disconnected/dead/ghost in `HealthBar`) with plain fallback values (`1`/`1`) before touching live numeric unit data.
   - **Native percent & gradient color curves**: Both implement `GetNativeValue(frame, deficit)` using `UnitHealthPercent(unit, false, curve)` / `UnitPowerPercent(unit, nil, false, curve)` with `PitBull4.Compat.GetReverseCurve()`. `HealthBar` also drives health gradient colors natively via `C_CurveUtil.CreateColorCurve()` + `UnitHealthPercent(unit, true, curve)` with secret RGB passthrough in `BetterStatusBar` / `BarModules`.
   - **Safe reads**: `HealthBar` uses `securecallfunction` / `pcall` + `SafeBoolean` / `SafeNumber`; `PowerBar` guards `UnitPowerType`, `UnitPowerMax`, and `UnitPower` with `IsValueAccessible`, `SafeNumber`, and `pcall`.

4. **`CastBar` (`Modules/CastBar/CastBar.lua`)**:
   - **Native 12.1 duration & secret-cast overlay**: Uses `C_Secrets.ShouldUnitSpellCastingBeSecret(unit)` (`unit_casting_is_secret`), `UnitCastingDuration`/`UnitChannelDuration` fed into `StatusBar:SetTimerDuration`, `EvaluateColorValueFromBoolean` for uninterruptible tinting, `SetAlphaFromBoolean` for the uninterruptible shield, and a target/focus kick-readiness marker driven by native duration objects.

5. **`VisualHeal` (`Modules/VisualHeal/VisualHeal.lua`)**:
   - **Native 12.1 heal/absorb prediction**: Uses `CreateUnitHealPredictionCalculator` + `UnitGetDetailedHealPrediction` feeding chained native `StatusBar`s for incoming heals, damage absorbs, and heal absorbs, with `SetAlphaFromBoolean` driving the over-absorb glow.

6. **`RangeFader` / `FaderModule` & `CombatFader` (`Modules/RangeFader/RangeFader.lua`, `ModuleHandling/FaderModule.lua`, `Modules/CombatFader/CombatFader.lua`)**:
   - **`RangeFader` / `FaderModule`**: Implements `GetSecretOpacity` + `SetAlphaFromBoolean` so secret `UnitInRange` booleans drive frame opacity natively without Lua branching.
   - **`CombatFader`**: Returns `"in_combat"` (full visibility) in config mode, before `PitBull4.world_ready`, when `PitBull4:HasRestrictedUnitData()` is true, or when `pcall(read_player_health)` returns inaccessible values (`IsValueAccessible`), and reads combat/target/power state via `SafeBoolean`, `SafeNumber`, and `SafeString`.

7. **`ManaSpark` & `EnergySpark` (`Modules/ManaSpark_Classic/ManaSpark.lua`, `Modules/EnergySpark_Classic/EnergySpark.lua`)**:
   - **Native 12.1 spark animation (zero `OnUpdate`)**: Both animate an overlay `StatusBar` via `C_DurationUtil.CreateDuration()` + `StatusBar:SetTimerDuration(dur, Immediate, ElapsedTime)` with an `AnimationGroup` `OnFinished` callback chaining 2s ticks (and `UNIT_SPELLCAST_SUCCEEDED` + `C_Spell.GetSpellPowerCost` for the 5-second rule in `ManaSpark`). All `UnitPower`/`UnitPowerMax`/`UnitPowerType` reads are guarded via `Compat.IsValueAccessible` / `Utils.SafeNumber` / `Utils.SafeEqual`.

8. **`LuaTexts` (`Modules/LuaTexts/LuaTexts.lua`, `Modules/LuaTexts/ScriptEnv.lua`)**:
   - **Secret-safe text & number formatting**: `Short`, `Shorter`, and `VeryShort` support secret numbers via `CreateAbbreviateConfig` + `AbbreviateNumbers`; adds `HPPercent`, `PowerPercent`, `MissingHP`, and `MissingPower` helpers; routes single secret return values directly to `FontString:SetText` and multi-arg returns through `SetFormattedText` passthrough; guards `UnitIsUnit`, `Name`, `Angle`, `Paren`, and `SeparateDigits` against secret operations.

9. **`Highlight` & Other Secret-Value / Forever Adaptations**:
   - **`Highlight` (`Modules/Highlight/Highlight.lua`)**: Wraps `UnitIsUnit(frame.unit, "target")` in `pcall` and evaluates the result with `SafeBoolean(same_unit, false)` in `ShouldShow`.
   - **`ComboPoints`**: Checks `C_Secrets.ShouldSpellAuraBeSecret` and `canaccesstable` when reading Overflowing Power aura stacks.
   - **`RoleIcon`, `LeaderIcon`, `RaidTargetIcon`**: Scrub secret return values with `_G.scrubsecretvalues` / `_G.issecretvalue`.
   - **`PvPIcon`**: Guards against secret unit identities via `PitBull4.Utils.IsUnitIdentitySecret(unit)`.
   - **`HideBlizzard`**: Comments note secret alpha handling (passing alpha directly to native display methods) and `ArenaEnemyFramesContainer` support for Retail/Forever battleground flag carriers.
