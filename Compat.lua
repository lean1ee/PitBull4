local addon_name, namespace = ...
local Compat = {}
namespace.Compat = Compat

Compat.AddonName = addon_name
Compat.ProjectID = WOW_PROJECT_ID

local function is_project(project)
	return project ~= nil and WOW_PROJECT_ID == project
end

Compat.IsRetail = is_project(WOW_PROJECT_MAINLINE)
Compat.IsEra = is_project(WOW_PROJECT_CLASSIC)
Compat.IsTBC = is_project(WOW_PROJECT_BURNING_CRUSADE_CLASSIC)
Compat.IsWrath = is_project(WOW_PROJECT_WRATH_CLASSIC)
Compat.IsCata = is_project(WOW_PROJECT_CATACLYSM_CLASSIC)
Compat.IsMists = is_project(WOW_PROJECT_MISTS_CLASSIC)
Compat.IsForever = is_project(WOW_PROJECT_CAMELOT or 18)
Compat.IsClassic = Compat.IsEra or Compat.IsTBC or Compat.IsWrath or Compat.IsCata or Compat.IsMists
Compat.Client = Compat.IsRetail and "mainline"
	or Compat.IsForever and "camelot"
	or Compat.IsEra and "vanilla"
	or Compat.IsTBC and "tbc"
	or Compat.IsWrath and "wrath"
	or Compat.IsCata and "cata"
	or Compat.IsMists and "mists"
	or "unknown"

local classic_expansion = GetClassicExpansionLevel
function Compat.GetExpansionLevel()
	-- Camelot's modern APIs do not add expansion-specific classes/resources.
	if Compat.IsForever or Compat.IsEra then
		return LE_EXPANSION_CLASSIC or 0
	end
	if classic_expansion and (Compat.IsClassic or Compat.IsRetail) then
		return classic_expansion()
	end
	if Compat.IsRetail and GetExpansionLevel then
		return GetExpansionLevel()
	end
	return 0
end
Compat.ExpansionLevel = Compat.GetExpansionLevel()
Compat.UsesSpecializations = Compat.IsRetail or (Compat.IsClassic and Compat.ExpansionLevel >= (LE_EXPANSION_MISTS_OF_PANDARIA or 4))

function Compat.ExpansionAtLeast(level)
	if level == nil then
		return false
	end
	return Compat.ExpansionLevel >= level
end

function Compat.ExpansionAtMost(level)
	if level == nil then
		return false
	end
	return Compat.ExpansionLevel <= level
end

local access_value = canaccessvalue
local secret_value = issecretvalue
function Compat.IsValueAccessible(value)
	if value == nil then
		return true
	end
	if access_value then
		return access_value(value)
	end
	if secret_value then
		return not secret_value(value)
	end
	return true
end

local access_table = canaccesstable
local secret_table = issecrettable
function Compat.IsTableAccessible(tbl)
	if tbl == nil then
		return true
	end
	if access_table then
		return access_table(tbl)
	end
	if secret_table then
		local ok, is_secret = pcall(secret_table, tbl)
		return ok and not is_secret
	end
	return true
end

local scrub_values = scrubsecretvalues or scrub
function Compat.ScrubValue(value)
	if value == nil or not Compat.IsValueAccessible(value) then
		return nil
	end
	if scrub_values then
		return scrub_values(value)
	end
	return value
end

local event_valid = C_EventUtils and C_EventUtils.IsEventValid
function Compat.IsEventValid(event)
	return event_valid ~= nil and event_valid(event)
end
function Compat.RegisterOptionalEvent(module, event, method)
	if Compat.IsEventValid(event) then
		module:RegisterEvent(event, method)
		return true
	end
	return false
end

local restriction_state = C_RestrictedActions and C_RestrictedActions.GetAddOnRestrictionState or GetAddOnRestrictionState
Compat.GetRestrictionState = restriction_state
Compat.HasRestrictionState = restriction_state ~= nil and Enum ~= nil
	and Enum.AddOnRestrictionState ~= nil and Enum.AddOnRestrictionType ~= nil

local reverse_curve = CurveConstants and CurveConstants.Reverse
function Compat.GetReverseCurve()
	if not reverse_curve and C_CurveUtil and C_CurveUtil.CreateCurve then
		reverse_curve = C_CurveUtil.CreateCurve()
		reverse_curve:AddPoint(0, 1)
		reverse_curve:AddPoint(1, 0)
	end
	return reverse_curve
end

-- Save individual functions; adapters never modify Blizzard namespace tables.
local native_addons = C_AddOns or {}
local AddOns = {}
Compat.AddOns = AddOns
local addon_fallbacks = {
	GetNumAddOns = GetNumAddOns,
	GetAddOnInfo = GetAddOnInfo,
	GetAddOnDependencies = GetAddOnDependencies,
	GetAddOnMetadata = GetAddOnMetadata,
	IsAddOnLoadOnDemand = IsAddOnLoadOnDemand,
	DisableAddOn = DisableAddOn,
	LoadAddOn = LoadAddOn,
	IsAddOnLoaded = IsAddOnLoaded,
}
for name, fallback in pairs(addon_fallbacks) do
	AddOns[name] = native_addons[name] or fallback
end
for _, name in ipairs({ "GetNumAddOns", "GetAddOnInfo", "GetAddOnDependencies", "GetAddOnMetadata", "IsAddOnLoadOnDemand", "DisableAddOn", "LoadAddOn", "IsAddOnLoaded" }) do
	AddOns[name] = AddOns[name] or native_addons[name]
end
local native_enable_state = native_addons.GetAddOnEnableState
local legacy_enable_state = GetAddOnEnableState
local player_name = UnitName
function AddOns.GetAddOnEnableState(name, character)
	if native_enable_state then
		return native_enable_state(name, character)
	end
	if legacy_enable_state then
		return legacy_enable_state(character or player_name("player"), name)
	end
	return 0
end

local native_spell = C_Spell or {}
local Spell = {}
Compat.Spell = Spell
local native_name = native_spell.GetSpellName
local native_texture = native_spell.GetSpellTexture
local native_info = native_spell.GetSpellInfo
local native_exists = native_spell.DoesSpellExist
local native_range = native_spell.IsSpellInRange
local native_cooldown = native_spell.GetSpellCooldown
local native_identifier = native_spell.GetSpellIDForSpellIdentifier
local legacy_info = GetSpellInfo
local legacy_range = IsSpellInRange
local legacy_cooldown = GetSpellCooldown
local native_spellbook = C_SpellBook or {}
local native_spell_known = native_spellbook.IsSpellKnown
local native_spell_in_book = native_spellbook.IsSpellKnownOrInSpellBook or native_spellbook.IsSpellInSpellBook
local legacy_player_spell = IsPlayerSpell
local legacy_spell_known = IsSpellKnown

function Spell.GetSpellInfo(spell)
	if native_info then
		return native_info(spell)
	end
	if legacy_info then
		local name, _, icon, cast_time, min_range, max_range, id, original_icon = legacy_info(spell)
		if name then
			return { name = name, iconID = icon, castTime = cast_time, minRange = min_range, maxRange = max_range, spellID = id, originalIconID = original_icon }
		end
	end
end

function Spell.GetSpellName(spell)
	if native_name then
		return native_name(spell)
	end
	local info = Spell.GetSpellInfo(spell)
	return info and info.name
end

function Spell.GetSpellTexture(spell)
	if native_texture then
		return native_texture(spell)
	end
	local info = Spell.GetSpellInfo(spell)
	return info and info.iconID
end

function Spell.DoesSpellExist(spell)
	if native_exists then
		return native_exists(spell)
	end
	return Spell.GetSpellInfo(spell) ~= nil
end

function Spell.IsSpellInRange(spell, unit)
	if native_range then
		local result = native_range(spell, unit)
		if Compat.IsValueAccessible(result) and result ~= nil then
			return result == true or result == 1
		end
		return nil
	end
	if legacy_range then
		local result = legacy_range(spell, unit)
		if Compat.IsValueAccessible(result) and result ~= nil then
			return result == 1 or result == true
		end
	end
end

function Spell.GetSpellCooldown(spell)
	if spell == nil or not Compat.IsValueAccessible(spell) then
		return nil
	end
	if native_cooldown then
		local ok, info = pcall(native_cooldown, spell)
		if ok and type(info) == "table" and Compat.IsTableAccessible(info) then
			return info
		end
		return nil
	end
	if legacy_cooldown then
		local ok, start, duration, enabled, rate = pcall(legacy_cooldown, spell)
		if ok and start ~= nil then
			return { startTime = start, duration = duration, isEnabled = enabled == 1 or enabled == true, modRate = rate or 1 }
		end
	end
end

function Spell.GetSpellIDForSpellIdentifier(spell)
	if native_identifier then
		return native_identifier(spell)
	end
	local info = Spell.GetSpellInfo(spell)
	return info and info.spellID
end

function Spell.IsPlayerSpell(spell)
	if legacy_player_spell then
		return legacy_player_spell(spell)
	end
	if native_spell_known and native_spell_known(spell) then
		return true
	end
	if native_spell_in_book and native_spell_in_book(spell) then
		return true
	end
	if legacy_spell_known then
		return legacy_spell_known(spell)
	end
	return false
end

function Spell.IsSpellKnown(spell, is_pet)
	if legacy_spell_known then
		return legacy_spell_known(spell, is_pet)
	end
	local bank = is_pet and (Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Pet or 1)
		or (Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0)
	if native_spell_known and native_spell_known(spell, bank) then
		return true
	end
	if native_spell_in_book and native_spell_in_book(spell, bank) then
		return true
	end
	return false
end

local specs = C_SpecializationInfo or {}
local native_get_spec = specs.GetSpecialization or GetSpecialization
Compat.HasSpecialization = type(native_get_spec) == "function"
function Compat.GetSpecialization(...)
	if native_get_spec then
		return native_get_spec(...)
	end
end
Compat.GetActiveSpecGroup = specs.GetActiveSpecGroup or GetActiveSpecGroup

local native_reputation = C_Reputation or {}
local native_gossip = C_GossipInfo or {}
local native_major_factions = C_MajorFactions or {}
local legacy_watched_faction_info = GetWatchedFactionInfo
local native_watched_faction_data = native_reputation.GetWatchedFactionData

local Reputation = {
	IsFactionParagon = native_reputation.IsFactionParagon,
	GetFactionParagonInfo = native_reputation.GetFactionParagonInfo,
	IsMajorFaction = native_reputation.IsMajorFaction,
	GetMajorFactionData = native_major_factions.GetMajorFactionData,
	GetFriendshipReputation = native_gossip.GetFriendshipReputation,
	GetFriendshipReputationRanks = native_gossip.GetFriendshipReputationRanks,
}
Compat.Reputation = Reputation

function Reputation.GetWatchedFactionInfo()
	if legacy_watched_faction_info then
		return legacy_watched_faction_info()
	end
	if native_watched_faction_data then
		local data = native_watched_faction_data()
		if data then
			return data.name, data.reaction, data.currentReactionThreshold, data.nextReactionThreshold, data.currentStanding, data.factionID
		end
	end
end
Compat.GetWatchedFactionInfo = Reputation.GetWatchedFactionInfo

local native_pvp = C_PvP or {}
Compat.PvP = {
	GetHonorRewardInfo = native_pvp.GetHonorRewardInfo,
}

local build_info = GetBuildInfo
function Compat.GetClientInfo()
	local version, build, date, interface
	if build_info then
		version, build, date, interface = build_info()
	end
	local manifest = AddOns.GetAddOnMetadata and AddOns.GetAddOnMetadata(addon_name, "X-PitBull4-Manifest")
	return { client = Compat.Client, project = Compat.ProjectID, version = version, build = build, date = date, interface = interface, manifest = manifest }
end
