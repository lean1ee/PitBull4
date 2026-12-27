-- Aura.lua : Core setup of the Aura module and event processing

local PitBull4 = _G.PitBull4
local L = PitBull4.L

local PitBull4_Aura = PitBull4:NewModule("Aura")

local C_UnitAuras = _G.C_UnitAuras
local C_CurveUtil = _G.C_CurveUtil
local CreateColor = _G.CreateColor
local Enum = _G.Enum
local GetAuraDataByIndex = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
local GetAuraDataByAuraInstanceID = C_UnitAuras and C_UnitAuras.GetAuraDataByAuraInstanceID
local IsAuraFilteredOutByInstanceID = C_UnitAuras and C_UnitAuras.IsAuraFilteredOutByInstanceID
local GetAuraDispelTypeColor = C_UnitAuras and C_UnitAuras.GetAuraDispelTypeColor
local IsValueAccessible = PitBull4.Compat.IsValueAccessible
local IsTableAccessible = PitBull4.Compat.IsTableAccessible
local SafeBoolean = PitBull4.Utils.SafeBoolean
local SafeNumber = PitBull4.Utils.SafeNumber
local SafeString = PitBull4.Utils.SafeString
local pcall = _G.pcall
local MAX_AURA_SCAN_INDEX = 255

local KNOWN_DISPEL_TYPES = {
	Magic = true,
	Curse = true,
	Disease = true,
	Poison = true,
	Enrage = true,
}

local function SafeDispelName(value)
	local dispel_name = SafeString(value)
	if dispel_name == nil then
		return nil
	end
	if dispel_name == "" then
		return "Enrage"
	end
	if KNOWN_DISPEL_TYPES[dispel_name] then
		return dispel_name
	end
	return nil
end
PitBull4_Aura.SafeDispelName = SafeDispelName

local function IsAuraMine(entry)
	return entry and entry.isFromPlayerOrPlayerPet and true or false
end
PitBull4_Aura.IsAuraMine = IsAuraMine

local function MatchesInstanceFilter(unit, aura_instance_id, filter)
	if not IsAuraFilteredOutByInstanceID or not unit or aura_instance_id == nil then
		return nil
	end

	local ok, filtered_out = pcall(IsAuraFilteredOutByInstanceID, unit, aura_instance_id, filter)
	if not ok then
		return nil
	end

	local safe_filtered_out = SafeBoolean(filtered_out)
	if safe_filtered_out == nil then
		return nil
	end

	return not safe_filtered_out
end
PitBull4_Aura.MatchesInstanceFilter = MatchesInstanceFilter

local dispel_color_curve
local function clamp_channel(value, default)
	if type(value) ~= "number" then
		return default
	end
	if value > 1 then
		return 1
	elseif value < 0 then
		return 0
	end
	return value
end

local function make_color_rgba(color_table, fallback)
	local src = color_table or fallback
	local r = clamp_channel(src and src[1], 1)
	local g = clamp_channel(src and src[2], 0)
	local b = clamp_channel(src and src[3], 0)
	local a = clamp_channel(src and src[4], 1)
	return CreateColor(r, g, b, a)
end

function PitBull4_Aura.InvalidateDispelColorCurve()
	dispel_color_curve = nil
end

function PitBull4_Aura.GetAuraDispelColorObject(unit, aura_instance_id, type_colors)
	if not GetAuraDispelTypeColor or not C_CurveUtil or not C_CurveUtil.CreateColorCurve or not CreateColor then
		return nil
	end
	if not unit or aura_instance_id == nil or not type_colors then
		return nil
	end

	if not dispel_color_curve then
		dispel_color_curve = C_CurveUtil.CreateColorCurve()
		if Enum and Enum.LuaCurveType and Enum.LuaCurveType.Step then
			dispel_color_curve:SetType(Enum.LuaCurveType.Step)
		end
		local none_color = make_color_rgba(type_colors["nil"])
		dispel_color_curve:AddPoint(0, none_color)
		dispel_color_curve:AddPoint(1, make_color_rgba(type_colors.Magic, type_colors["nil"]))
		dispel_color_curve:AddPoint(2, make_color_rgba(type_colors.Curse, type_colors["nil"]))
		dispel_color_curve:AddPoint(3, make_color_rgba(type_colors.Disease, type_colors["nil"]))
		dispel_color_curve:AddPoint(4, make_color_rgba(type_colors.Poison, type_colors["nil"]))
		dispel_color_curve:AddPoint(5, none_color)
		dispel_color_curve:AddPoint(9, make_color_rgba(type_colors.Enrage, type_colors["nil"]))
		dispel_color_curve:AddPoint(10, none_color)
	end

	local ok, color_obj = pcall(GetAuraDispelTypeColor, unit, aura_instance_id, dispel_color_curve)
	if ok and color_obj ~= nil then
		return color_obj
	end
	return nil
end

function PitBull4_Aura.NormalizeAuraEntry(entry, index, set_consolidate, unit, is_buff)
	local raw_aura_instance_id = entry.auraInstanceID
	local is_applications_secret = not IsValueAccessible(entry.applications)
	local is_duration_secret = (not IsValueAccessible(entry.duration)) or (not IsValueAccessible(entry.expirationTime))
	local is_dispel_secret = not IsValueAccessible(entry.dispelName)
	local has_secret_fields = is_applications_secret
		or is_duration_secret
		or is_dispel_secret
		or not IsValueAccessible(entry.name)
		or not IsValueAccessible(entry.spellId)
		or not IsValueAccessible(entry.isFromPlayerOrPlayerPet)
		or not IsValueAccessible(raw_aura_instance_id)

	entry.index = index
	entry.unit = unit
	entry.raw_auraInstanceID = raw_aura_instance_id
	entry.is_secret = has_secret_fields
	entry.is_applications_secret = is_applications_secret
	entry.is_duration_secret = is_duration_secret
	entry.is_dispel_secret = is_dispel_secret

	entry.name = SafeString(entry.name)
	entry.spellId = SafeNumber(entry.spellId)
	entry.auraInstanceID = SafeNumber(raw_aura_instance_id)
	entry.applications = SafeNumber(entry.applications)
	entry.duration = SafeNumber(entry.duration)
	entry.expirationTime = SafeNumber(entry.expirationTime)
	entry.timeMod = SafeNumber(entry.timeMod) or 1

	local is_helpful = SafeBoolean(entry.isHelpful)
	local is_harmful = SafeBoolean(entry.isHarmful)
	if is_buff ~= nil then
		if is_helpful == nil then
			is_helpful = is_buff and true or false
		end
		if is_harmful == nil then
			is_harmful = not is_buff
		end
	end
	entry.isHelpful = is_helpful
	entry.isHarmful = is_harmful

	entry.isStealable = SafeBoolean(entry.isStealable)
	entry.isRaid = SafeBoolean(entry.isRaid)
	entry.canApplyAura = SafeBoolean(entry.canApplyAura)
	entry.isBossAura = SafeBoolean(entry.isBossAura)

	local is_from_player = SafeBoolean(entry.isFromPlayerOrPlayerPet)
	if is_from_player == nil and unit and raw_aura_instance_id ~= nil then
		local player_filter = (is_helpful or is_buff) and "HELPFUL|PLAYER" or "HARMFUL|PLAYER"
		is_from_player = MatchesInstanceFilter(unit, raw_aura_instance_id, player_filter)
	end
	entry.isFromPlayerOrPlayerPet = is_from_player
	entry.nameplateShowPersonal = SafeBoolean(entry.nameplateShowPersonal)
	entry.nameplateShowAll = SafeBoolean(entry.nameplateShowAll)
	entry.isNameplateOnly = SafeBoolean(entry.isNameplateOnly)
	entry.canActivePlayerDispel = SafeBoolean(entry.canActivePlayerDispel)
	entry.isTankRoleAura = SafeBoolean(entry.isTankRoleAura)
	entry.isDPSRoleAura = SafeBoolean(entry.isDPSRoleAura)
	entry.isHealerRoleAura = SafeBoolean(entry.isHealerRoleAura)
	entry.sourceUnit = is_from_player and "player" or nil
	entry.dispelName = SafeDispelName(entry.dispelName)

	if set_consolidate then
		entry.shouldConsolidate = SafeBoolean(entry.shouldConsolidate, false)
	end

	return entry
end

local function is_secret_aura_table(aura)
	if type(aura) ~= "table" then return false end
	return not IsTableAccessible(aura)
end

-- Query C_UnitAuras.GetAuraDataByIndex safely. On Midnight/Forever, aura
-- entries in combat are returned as accessible tables with secret field values
-- (which NormalizeAuraEntry preserves for native widget sinks). Only return
-- (nil, true) to skip an index if the returned table itself is inaccessible;
-- a normal nil aura marks the end of the list.
function PitBull4_Aura.GetAccessibleAuraDataByIndex(unit, index, filter)
	if index > MAX_AURA_SCAN_INDEX or not GetAuraDataByIndex then
		return nil, false
	end

	local ok, aura = pcall(GetAuraDataByIndex, unit, index, filter)
	if not ok or aura == nil then
		return nil, false
	end
	if is_secret_aura_table(aura) then
		return nil, true
	end

	return aura, false
end

function PitBull4_Aura.GetAccessibleAuraDataByAuraInstanceID(unit, aura_instance_id)
	if not GetAuraDataByAuraInstanceID or aura_instance_id == nil then
		return nil
	end

	local ok, aura = pcall(GetAuraDataByAuraInstanceID, unit, aura_instance_id)
	if not ok or aura == nil or is_secret_aura_table(aura) then
		return nil
	end

	return aura
end

PitBull4_Aura:SetModuleType("custom")
PitBull4_Aura:SetName(L["Aura"])
PitBull4_Aura:SetDescription(L["Shows buffs and debuffs for PitBull4 frames."])

PitBull4_Aura.OnProfileChanged_funcs = {}

local timerFrame = CreateFrame("Frame")
timerFrame:Hide()
local timer = 0
local elapsed_since_text_update = 0
timerFrame:SetScript("OnUpdate",function(self, elapsed)
	timer = timer + elapsed
	if timer >= 0.2 then
		PitBull4_Aura:OnUpdate()
		timer = 0
	end

	local next_text_update = PitBull4_Aura.next_text_update
	if next_text_update then
		next_text_update = next_text_update - elapsed
		elapsed_since_text_update = elapsed_since_text_update + elapsed
		if next_text_update <= 0 then
			next_text_update = PitBull4_Aura:UpdateCooldownTexts(elapsed_since_text_update)
			elapsed_since_text_update = 0
		end
		PitBull4_Aura.next_text_update = next_text_update
	end
end)


function PitBull4_Aura:OnEnable()
	self:UsesAuraContainer()
	self:RegisterEvent("PLAYER_REGEN_DISABLED", "UpdateAll")
	self:RegisterEvent("PLAYER_REGEN_ENABLED", "OnRestrictionLift")
	self:RegisterEvent("UNIT_AURA")
	self:RegisterEvent("PLAYER_TARGET_CHANGED", "RefreshDynamicUnitContainers")
	self:RegisterEvent("PLAYER_FOCUS_CHANGED", "RefreshDynamicUnitContainers")
	self:RegisterEvent("UNIT_PET", "RefreshDynamicUnitContainers")
	PitBull4.Compat.RegisterOptionalEvent(self, "INSTANCE_ENCOUNTER_ENGAGE_UNIT", "RefreshDynamicUnitContainers")
	self:RegisterEvent("PLAYER_ENTERING_WORLD", "DrainDeferredContainerRestyles")
	self:RegisterEvent("ZONE_CHANGED_NEW_AREA", "DrainDeferredContainerRestyles")
	PitBull4.Compat.RegisterOptionalEvent(self, "ENCOUNTER_END", "DrainDeferredContainerRestyles")
	timerFrame:Show()

	-- Rescan spells that can change what we can dispel and purge.
	self:RegisterEvent("PLAYER_TALENT_UPDATE", "OnSpellsChanged")
	self:RegisterEvent("SPELLS_CHANGED", "OnSpellsChanged")
	self:OnSpellsChanged()
end

function PitBull4_Aura:OnSpellsChanged()
	if self.PLAYER_TALENT_UPDATE then
		self:PLAYER_TALENT_UPDATE()
	end
	if self.OnHighlightSpellsChanged then
		self:OnHighlightSpellsChanged()
	end
end

function PitBull4_Aura:OnRestrictionLift()
	if self.DrainDeferredContainerRestyles then
		self:DrainDeferredContainerRestyles()
	end
	self:UpdateAll()
end

function PitBull4_Aura:OnDisable()
	timerFrame:Hide()
end

function PitBull4_Aura:OnProfileChanged()
	self.InvalidateDispelColorCurve()
	if self.InvalidateAuraContainerColors then
		self:InvalidateAuraContainerColors()
	end
	if self.MarkAllContainersDirtyStyle then
		self:MarkAllContainersDirtyStyle()
	end
	local funcs = self.OnProfileChanged_funcs
	for i = 1, #funcs do
		funcs[i](self)
	end
end

function PitBull4_Aura:ClearFrame(frame)
	self:ClearAuras(frame)
	if self.ClearAuraContainers then
		self:ClearAuraContainers(frame)
	end
	if frame.aura_highlight then
		frame.aura_highlight = frame.aura_highlight:Delete()
	end
end

PitBull4_Aura.OnHide = PitBull4_Aura.ClearFrame

function PitBull4_Aura:UpdateFrame(frame)
	self:UpdateSkin(frame)
	if not frame.force_show and self.UsesAuraContainer and self:UsesAuraContainer() then
		self:ClearAuras(frame)
		self:UpdateAuraContainers(frame)
		return
	end
	if self.HideAuraContainers then
		self:HideAuraContainers(frame)
	end
	self:UpdateAuras(frame)
	self:LayoutAuras(frame)
end

function PitBull4_Aura:LibSharedMedia_Registered(event, mediatype, key)
	if mediatype == "font" then
		self:UpdateAll()
	end
end
