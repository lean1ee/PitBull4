local PitBull4 = _G.PitBull4
local L = PitBull4.L

local Compat = PitBull4.Compat
local IsValueAccessible = Compat.IsValueAccessible
local SafeNumber = PitBull4.Utils.SafeNumber
local SafeString = PitBull4.Utils.SafeString
local FrameHasUnit = PitBull4.Utils.FrameHasUnit

local CreateFrame = _G.CreateFrame
local CreateUnitHealPredictionCalculator = _G.CreateUnitHealPredictionCalculator
local UnitGetDetailedHealPrediction = _G.UnitGetDetailedHealPrediction
local UnitGetIncomingHeals = _G.UnitGetIncomingHeals
local UnitGetTotalAbsorbs = _G.UnitGetTotalAbsorbs
local UnitGetTotalHealAbsorbs = _G.UnitGetTotalHealAbsorbs
local UnitHealth = _G.UnitHealth
local UnitHealthMax = _G.UnitHealthMax
local Enum = _G.Enum
local pcall = _G.pcall
local type = _G.type
local unpack = _G.unpack or table.unpack

local EPSILON = 1e-5
local DEFAULT_TEXTURE = [[Interface\TargetingFrame\UI-StatusBar]]
local OVERABSORB_GLOW_TEXTURE = [[Interface\RaidFrame\Shield-Overshield]]
local OVERABSORB_GLOW_SIZE = 16

local PitBull4_VisualHeal = PitBull4:NewModule("VisualHeal")

PitBull4_VisualHeal:SetModuleType("custom")
PitBull4_VisualHeal:SetName(L["Visual heal"])
PitBull4_VisualHeal:SetDescription(L["Visualises healing done by you and your group members before it happens."])
PitBull4_VisualHeal:SetDefaults({
	show_overheal = true,
	show_overabsorb = true,
	show_heal_absorb = true,
}, {
	incoming_color = { 0.4, 0.6, 0.4, 0.75 },
	outgoing_color = { 0, 1, 0, 1 },
	outgoing_color_overheal = { 1, 0, 0, 0.65 },
	absorb_color = { 0.4, 0.258, 0.619, 1 },
	heal_absorb_color = { 0.8, 0.15, 0.15, 0.75 },
	auto_luminance = true,
})

local heal_calculator

local function get_heal_calculator()
	if heal_calculator ~= nil then
		return heal_calculator or nil
	end
	if not (CreateUnitHealPredictionCalculator and UnitGetDetailedHealPrediction) then
		heal_calculator = false
		return nil
	end
	local calc = CreateUnitHealPredictionCalculator()
	if not calc then
		heal_calculator = false
		return nil
	end
	if calc.SetMaximumHealthMode and Enum and Enum.UnitMaximumHealthMode then
		calc:SetMaximumHealthMode(Enum.UnitMaximumHealthMode.Default)
	end
	if calc.SetIncomingHealClampMode and Enum and Enum.UnitIncomingHealClampMode then
		calc:SetIncomingHealClampMode(Enum.UnitIncomingHealClampMode.MaximumHealth)
	end
	if calc.SetDamageAbsorbClampMode and Enum and Enum.UnitDamageAbsorbClampMode then
		calc:SetDamageAbsorbClampMode(Enum.UnitDamageAbsorbClampMode.MissingHealth)
	end
	if calc.SetHealAbsorbClampMode and Enum and Enum.UnitHealAbsorbClampMode then
		calc:SetHealAbsorbClampMode(Enum.UnitHealAbsorbClampMode.MaximumHealth)
	end
	if calc.SetHealAbsorbMode and Enum and Enum.UnitHealAbsorbMode then
		calc:SetHealAbsorbMode(Enum.UnitHealAbsorbMode.ReducedByIncomingHeals)
	end
	heal_calculator = calc
	return calc
end

local function clamp(value, min_val, max_val)
	if value < min_val then
		return min_val
	elseif value > max_val then
		return max_val
	else
		return value
	end
end

local function get_health_fill(health_bar)
	if health_bar.native_bar and health_bar.native_bar:IsShown() and health_bar.native_bar.GetStatusBarTexture then
		local tex = health_bar.native_bar:GetStatusBarTexture()
		if tex then
			return tex
		end
	end
	if health_bar.public_values == false and health_bar.barTexture then
		return health_bar.barTexture
	end
	if health_bar.fg then
		return health_bar.fg
	end
	return health_bar
end

local function sync_overlay_size(overlay, width, height)
	if not overlay or not width or not height or width <= 0 or height <= 0 then
		return
	end
	if overlay.width == width and overlay.height == height then
		return
	end
	overlay.width = width
	overlay.height = height
	overlay.incoming_my:SetSize(width, height)
	overlay.incoming_other:SetSize(width, height)
	overlay.damage_absorb:SetSize(width, height)
	overlay.heal_absorb:SetSize(width, height)
end

local function on_health_bar_size_changed(health_bar, width, height)
	sync_overlay_size(health_bar._vh_overlay, width, height)
end

local function create_status_bar(parent, draw_sublevel)
	local bar = CreateFrame("StatusBar", nil, parent)
	bar:EnableMouse(false)
	bar:SetStatusBarTexture(DEFAULT_TEXTURE)
	local fill = bar:GetStatusBarTexture()
	if fill then
		fill:SetDrawLayer("ARTWORK", draw_sublevel)
	end
	bar:SetMinMaxValues(0, 1)
	bar:SetValue(0)
	return bar
end

local function reset_overlay_cache(overlay)
	overlay.orientation = nil
	overlay.reverse = nil
	overlay.deficit = nil
	overlay.show_overheal = nil
	overlay.hp_fill = nil
	overlay.texture = nil
	overlay.base_level = nil
	overlay.width = nil
	overlay.height = nil
end

local function get_or_create_overlay(frame, health_bar)
	local overlay = frame.VisualHeal
	if overlay and overlay.health_bar ~= health_bar then
		if overlay.health_bar and overlay.health_bar._vh_overlay == overlay then
			overlay.health_bar._vh_overlay = nil
		end
		overlay.clip:SetParent(health_bar)
		overlay.clip:ClearAllPoints()
		overlay.clip:SetAllPoints(health_bar)
		overlay.unclipped:SetParent(health_bar)
		overlay.unclipped:ClearAllPoints()
		overlay.unclipped:SetAllPoints(health_bar)
		overlay.health_bar = health_bar
		reset_overlay_cache(overlay)
	end

	if not overlay then
		local clip = CreateFrame("Frame", nil, health_bar)
		clip:EnableMouse(false)
		clip:SetAllPoints(health_bar)
		clip:SetClipsChildren(true)

		local unclipped = CreateFrame("Frame", nil, health_bar)
		unclipped:EnableMouse(false)
		unclipped:SetAllPoints(health_bar)

		local incoming_my = create_status_bar(clip, 1)
		local incoming_other = create_status_bar(clip, 1)
		local damage_absorb = create_status_bar(clip, 1)
		local heal_absorb = create_status_bar(clip, 2)

		local overabsorb_host = CreateFrame("Frame", nil, clip)
		overabsorb_host:EnableMouse(false)
		overabsorb_host:SetAllPoints(clip)
		overabsorb_host:Hide()

		local overabsorb_glow = overabsorb_host:CreateTexture(nil, "OVERLAY")
		overabsorb_glow:SetTexture(OVERABSORB_GLOW_TEXTURE)
		overabsorb_glow:SetBlendMode("ADD")

		overlay = {
			health_bar = health_bar,
			clip = clip,
			unclipped = unclipped,
			incoming_my = incoming_my,
			incoming_other = incoming_other,
			damage_absorb = damage_absorb,
			heal_absorb = heal_absorb,
			overabsorb_host = overabsorb_host,
			overabsorb_glow = overabsorb_glow,
			shown = false,
		}
		frame.VisualHeal = overlay
	end

	health_bar._vh_overlay = overlay
	if not health_bar._vh_size_hooked then
		health_bar._vh_size_hooked = true
		health_bar:HookScript("OnSizeChanged", on_health_bar_size_changed)
	end

	return overlay
end

local function apply_overlay_texture(overlay, texture)
	texture = texture or DEFAULT_TEXTURE
	if overlay.texture == texture then
		return false
	end
	overlay.texture = texture

	local incoming_my = overlay.incoming_my
	local incoming_other = overlay.incoming_other
	local damage_absorb = overlay.damage_absorb
	local heal_absorb = overlay.heal_absorb

	incoming_my:SetStatusBarTexture(texture)
	incoming_other:SetStatusBarTexture(texture)
	damage_absorb:SetStatusBarTexture(texture)
	heal_absorb:SetStatusBarTexture(texture)

	local fill = incoming_my:GetStatusBarTexture()
	if fill then fill:SetDrawLayer("ARTWORK", 1) end
	fill = incoming_other:GetStatusBarTexture()
	if fill then fill:SetDrawLayer("ARTWORK", 1) end
	fill = damage_absorb:GetStatusBarTexture()
	if fill then fill:SetDrawLayer("ARTWORK", 1) end
	fill = heal_absorb:GetStatusBarTexture()
	if fill then fill:SetDrawLayer("ARTWORK", 2) end

	return true
end

local function apply_overlay_levels(overlay, health_bar)
	local base_level = health_bar:GetFrameLevel()
	if overlay.base_level == base_level then
		return
	end
	overlay.base_level = base_level
	overlay.clip:SetFrameLevel(base_level + 2)
	overlay.unclipped:SetFrameLevel(base_level + 2)
	overlay.incoming_my:SetFrameLevel(base_level + 3)
	overlay.incoming_other:SetFrameLevel(base_level + 3)
	overlay.damage_absorb:SetFrameLevel(base_level + 3)
	overlay.heal_absorb:SetFrameLevel(base_level + 3)
	overlay.overabsorb_host:SetFrameLevel(base_level + 4)
end

local function apply_overlay_layout(overlay, health_bar, orientation, deficit, reverse, show_overheal, force_reanchor)
	orientation = orientation == "VERTICAL" and "VERTICAL" or "HORIZONTAL"
	deficit = not not deficit
	reverse = not not reverse
	show_overheal = not not show_overheal

	local hp_fill = get_health_fill(health_bar)
	local width, height = health_bar:GetWidth(), health_bar:GetHeight()
	sync_overlay_size(overlay, width, height)
	apply_overlay_levels(overlay, health_bar)

	if not force_reanchor
		and overlay.orientation == orientation
		and overlay.deficit == deficit
		and overlay.reverse == reverse
		and overlay.show_overheal == show_overheal
		and overlay.hp_fill == hp_fill then
		return
	end

	overlay.orientation = orientation
	overlay.deficit = deficit
	overlay.reverse = reverse
	overlay.show_overheal = show_overheal
	overlay.hp_fill = hp_fill

	local incoming_my = overlay.incoming_my
	local incoming_other = overlay.incoming_other
	local damage_absorb = overlay.damage_absorb
	local heal_absorb = overlay.heal_absorb
	local overabsorb_host = overlay.overabsorb_host
	local overabsorb_glow = overlay.overabsorb_glow

	local heal_parent = show_overheal and overlay.unclipped or overlay.clip
	if incoming_my:GetParent() ~= heal_parent then
		incoming_my:SetParent(heal_parent)
		incoming_other:SetParent(heal_parent)
		local bar_level = overlay.base_level + 3
		incoming_my:SetFrameLevel(bar_level)
		incoming_other:SetFrameLevel(bar_level)
	end

	local grow_reverse = (deficit ~= reverse)
	local ha_reverse = not grow_reverse

	incoming_my:SetOrientation(orientation)
	incoming_other:SetOrientation(orientation)
	damage_absorb:SetOrientation(orientation)
	heal_absorb:SetOrientation(orientation)

	incoming_my:SetReverseFill(grow_reverse)
	incoming_other:SetReverseFill(grow_reverse)
	damage_absorb:SetReverseFill(grow_reverse)
	heal_absorb:SetReverseFill(ha_reverse)

	incoming_my:ClearAllPoints()
	incoming_other:ClearAllPoints()
	damage_absorb:ClearAllPoints()
	heal_absorb:ClearAllPoints()
	overabsorb_glow:ClearAllPoints()

	local my_tex = incoming_my:GetStatusBarTexture() or incoming_my
	local other_tex = incoming_other:GetStatusBarTexture() or incoming_other

	if orientation == "VERTICAL" then
		local seam_edge = reverse and "BOTTOM" or "TOP"
		local hp_seam_a = seam_edge .. "LEFT"
		local hp_seam_b = seam_edge .. "RIGHT"

		local fwd_origin = grow_reverse and "TOP" or "BOTTOM"
		local fwd_lead = grow_reverse and "BOTTOM" or "TOP"
		local fwd_a = fwd_origin .. "LEFT"
		local fwd_b = fwd_origin .. "RIGHT"
		local lead_a = fwd_lead .. "LEFT"
		local lead_b = fwd_lead .. "RIGHT"

		incoming_my:SetPoint(fwd_a, hp_fill, hp_seam_a, 0, 0)
		incoming_my:SetPoint(fwd_b, hp_fill, hp_seam_b, 0, 0)

		incoming_other:SetPoint(fwd_a, my_tex, lead_a, 0, 0)
		incoming_other:SetPoint(fwd_b, my_tex, lead_b, 0, 0)

		damage_absorb:SetPoint(fwd_a, other_tex, lead_a, 0, 0)
		damage_absorb:SetPoint(fwd_b, other_tex, lead_b, 0, 0)

		local ha_origin = ha_reverse and "TOP" or "BOTTOM"
		heal_absorb:SetPoint(ha_origin .. "LEFT", hp_fill, hp_seam_a, 0, 0)
		heal_absorb:SetPoint(ha_origin .. "RIGHT", hp_fill, hp_seam_b, 0, 0)

		local far_edge = grow_reverse and "BOTTOM" or "TOP"
		overabsorb_glow:SetSize(0, OVERABSORB_GLOW_SIZE)
		overabsorb_glow:SetPoint("LEFT", overabsorb_host, far_edge .. "LEFT", 0, 0)
		overabsorb_glow:SetPoint("RIGHT", overabsorb_host, far_edge .. "RIGHT", 0, 0)
		overabsorb_glow:SetTexCoord(0, 1, 1, 1, 0, 0, 1, 0)
	else
		local seam_edge = reverse and "LEFT" or "RIGHT"
		local hp_seam_a = "TOP" .. seam_edge
		local hp_seam_b = "BOTTOM" .. seam_edge

		local fwd_origin = grow_reverse and "RIGHT" or "LEFT"
		local fwd_lead = grow_reverse and "LEFT" or "RIGHT"
		local fwd_a = "TOP" .. fwd_origin
		local fwd_b = "BOTTOM" .. fwd_origin
		local lead_a = "TOP" .. fwd_lead
		local lead_b = "BOTTOM" .. fwd_lead

		incoming_my:SetPoint(fwd_a, hp_fill, hp_seam_a, 0, 0)
		incoming_my:SetPoint(fwd_b, hp_fill, hp_seam_b, 0, 0)

		incoming_other:SetPoint(fwd_a, my_tex, lead_a, 0, 0)
		incoming_other:SetPoint(fwd_b, my_tex, lead_b, 0, 0)

		damage_absorb:SetPoint(fwd_a, other_tex, lead_a, 0, 0)
		damage_absorb:SetPoint(fwd_b, other_tex, lead_b, 0, 0)

		local ha_origin = ha_reverse and "RIGHT" or "LEFT"
		heal_absorb:SetPoint("TOP" .. ha_origin, hp_fill, hp_seam_a, 0, 0)
		heal_absorb:SetPoint("BOTTOM" .. ha_origin, hp_fill, hp_seam_b, 0, 0)

		local far_edge = grow_reverse and "LEFT" or "RIGHT"
		overabsorb_glow:SetSize(OVERABSORB_GLOW_SIZE, 0)
		overabsorb_glow:SetPoint("TOP", overabsorb_host, "TOP" .. far_edge, 0, 0)
		overabsorb_glow:SetPoint("BOTTOM", overabsorb_host, "BOTTOM" .. far_edge, 0, 0)
		overabsorb_glow:SetTexCoord(0, 1, 0, 1)
	end
end

local function apply_overlay_colors(overlay, db, unit, mine, others, max_health)
	local r_in, g_in, b_in, a_in = unpack(db.incoming_color)
	overlay.incoming_other:SetStatusBarColor(r_in, g_in, b_in, a_in)

	local r_out, g_out, b_out, a_out = unpack(db.outgoing_color)
	if unit
		and IsValueAccessible(mine)
		and IsValueAccessible(others)
		and IsValueAccessible(max_health) then
		local raw_cur = UnitHealth and UnitHealth(unit)
		if IsValueAccessible(raw_cur) then
			local cur_n = SafeNumber(raw_cur, 0)
			local max_n = SafeNumber(max_health, 0)
			local my_n = SafeNumber(mine, 0)
			local other_n = SafeNumber(others, 0)
			if max_n > 0 and my_n > 0 then
				local waste = clamp((cur_n + other_n + my_n - max_n) / my_n, 0, 1)
				if waste > 0 then
					local r2, g2, b2, a2 = unpack(db.outgoing_color_overheal)
					local inv = 1 - waste
					r_out = r_out * inv + r2 * waste
					g_out = g_out * inv + g2 * waste
					b_out = b_out * inv + b2 * waste
					a_out = a_out * inv + a2 * waste
				end
			end
		end
	end

	if db.auto_luminance then
		local high = math.max(r_out, g_out, b_out, EPSILON)
		r_out, g_out, b_out = r_out / high, g_out / high, b_out / high
	end
	overlay.incoming_my:SetStatusBarColor(r_out, g_out, b_out, a_out)

	local r_abs, g_abs, b_abs, a_abs = unpack(db.absorb_color)
	overlay.damage_absorb:SetStatusBarColor(r_abs, g_abs, b_abs, a_abs)

	local r_ha, g_ha, b_ha, a_ha = unpack(db.heal_absorb_color)
	overlay.heal_absorb:SetStatusBarColor(r_ha, g_ha, b_ha, a_ha)
end

local function show_overlay(overlay)
	if not overlay.shown then
		overlay.shown = true
		overlay.clip:Show()
		overlay.unclipped:Show()
	end
end

function PitBull4_VisualHeal:ShowExampleFrame(frame, health_bar)
	local overlay = get_or_create_overlay(frame, health_bar)
	local layout_db = self:GetLayoutDB(frame)
	local retex = apply_overlay_texture(overlay, health_bar:GetTexture())
	apply_overlay_layout(
		overlay,
		health_bar,
		health_bar.orientation,
		health_bar.deficit,
		health_bar.reverse,
		layout_db.show_overheal,
		retex
	)

	apply_overlay_colors(overlay, self.db.profile.global, nil, nil, nil, nil)

	overlay.incoming_my:SetMinMaxValues(0, 1)
	overlay.incoming_my:SetValue(0.12)
	overlay.incoming_other:SetMinMaxValues(0, 1)
	overlay.incoming_other:SetValue(0.18)
	overlay.damage_absorb:SetMinMaxValues(0, 1)
	overlay.damage_absorb:SetValue(0.10)

	if layout_db.show_heal_absorb then
		overlay.heal_absorb:SetMinMaxValues(0, 1)
		overlay.heal_absorb:SetValue(0.12)
		overlay.heal_absorb:Show()
	else
		overlay.heal_absorb:SetMinMaxValues(0, 1)
		overlay.heal_absorb:SetValue(0)
		overlay.heal_absorb:Hide()
	end

	if layout_db.show_overabsorb then
		overlay.overabsorb_host:SetAlpha(1)
		overlay.overabsorb_host:Show()
	else
		overlay.overabsorb_host:Hide()
	end

	show_overlay(overlay)
	return true
end

local function register_optional_event(self, event, method, fallback_available)
	if Compat.RegisterOptionalEvent(self, event, method) then
		return
	end
	if fallback_available and not (_G.C_EventUtils and _G.C_EventUtils.IsEventValid) then
		self:RegisterEvent(event, method)
	end
end

function PitBull4_VisualHeal:OnEnable()
	self:RegisterEvent("UNIT_HEAL_PREDICTION")
	self:RegisterEvent("UNIT_HEALTH", "UNIT_HEAL_PREDICTION")
	self:RegisterEvent("UNIT_MAXHEALTH", "UNIT_HEAL_PREDICTION")
	register_optional_event(self, "UNIT_ABSORB_AMOUNT_CHANGED", "UNIT_HEAL_PREDICTION", UnitGetTotalAbsorbs ~= nil)
	register_optional_event(self, "UNIT_HEAL_ABSORB_AMOUNT_CHANGED", "UNIT_HEAL_PREDICTION", UnitGetTotalHealAbsorbs ~= nil)
end

function PitBull4_VisualHeal:UpdateFrame(frame)
	local health_bar = frame.HealthBar
	local unit = frame.best_unit or frame.unit
	if not health_bar or not unit then
		return self:ClearFrame(frame)
	end

	if PitBull4:IsInConfigMode() or frame.force_show then
		return self:ShowExampleFrame(frame, health_bar)
	end

	if not FrameHasUnit(frame) then
		return self:ClearFrame(frame)
	end

	local calc = get_heal_calculator()
	local max_health
	local mine = 0
	local others = 0
	local damage_absorb = 0
	local damage_absorb_clamped
	local has_clamp_bool = false
	local heal_absorb = 0

	if calc then
		local ok = pcall(UnitGetDetailedHealPrediction, unit, "player", calc)
		if not ok then
			return self:ClearFrame(frame)
		end

		if calc.GetMaximumHealth then
			max_health = calc:GetMaximumHealth()
		end
		if type(max_health) == "nil" and UnitHealthMax then
			max_health = UnitHealthMax(unit)
		end

		if calc.GetIncomingHeals then
			local _, my_val, other_val = calc:GetIncomingHeals()
			if type(my_val) ~= "nil" then
				mine = my_val
			end
			if type(other_val) ~= "nil" then
				others = other_val
			end
		end

		if calc.GetDamageAbsorbs then
			local da_val, da_clamped = calc:GetDamageAbsorbs()
			if type(da_val) ~= "nil" then
				damage_absorb = da_val
			end
			if type(da_clamped) ~= "nil" then
				damage_absorb_clamped = da_clamped
				has_clamp_bool = true
			end
		elseif UnitGetTotalAbsorbs then
			local da_val = UnitGetTotalAbsorbs(unit)
			if type(da_val) ~= "nil" then
				damage_absorb = da_val
			end
		end

		if calc.GetHealAbsorbs then
			local ha_val = calc:GetHealAbsorbs()
			if type(ha_val) ~= "nil" then
				heal_absorb = ha_val
			end
		elseif UnitGetTotalHealAbsorbs then
			local ha_val = UnitGetTotalHealAbsorbs(unit)
			if type(ha_val) ~= "nil" then
				heal_absorb = ha_val
			end
		end
	else
		if UnitHealthMax then
			max_health = UnitHealthMax(unit)
		end
		if UnitGetIncomingHeals then
			local my_val = UnitGetIncomingHeals(unit, "player")
			local all_val = UnitGetIncomingHeals(unit)
			if IsValueAccessible(my_val) and IsValueAccessible(all_val) then
				local my_n = SafeNumber(my_val, 0)
				local all_n = SafeNumber(all_val, 0)
				mine = my_n
				others = all_n > my_n and (all_n - my_n) or 0
			else
				if type(my_val) ~= "nil" then
					mine = my_val
				end
				if type(all_val) ~= "nil" then
					others = all_val
				end
			end
		end
		if UnitGetTotalAbsorbs then
			local da_val = UnitGetTotalAbsorbs(unit)
			if type(da_val) ~= "nil" then
				damage_absorb = da_val
			end
		end
		if UnitGetTotalHealAbsorbs then
			local ha_val = UnitGetTotalHealAbsorbs(unit)
			if type(ha_val) ~= "nil" then
				heal_absorb = ha_val
			end
		end
	end

	if type(max_health) == "nil" then
		max_health = 1
	end

	local layout_db = self:GetLayoutDB(frame)
	local show_overheal = layout_db.show_overheal
	local show_overabsorb = layout_db.show_overabsorb
	local show_heal_absorb = layout_db.show_heal_absorb

	local overlay = get_or_create_overlay(frame, health_bar)
	local retex = apply_overlay_texture(overlay, health_bar:GetTexture())
	apply_overlay_layout(
		overlay,
		health_bar,
		health_bar.orientation,
		health_bar.deficit,
		health_bar.reverse,
		show_overheal,
		retex
	)

	apply_overlay_colors(overlay, self.db.profile.global, unit, mine, others, max_health)

	overlay.incoming_my:SetMinMaxValues(0, max_health)
	overlay.incoming_my:SetValue(mine)

	overlay.incoming_other:SetMinMaxValues(0, max_health)
	overlay.incoming_other:SetValue(others)

	overlay.damage_absorb:SetMinMaxValues(0, max_health)
	overlay.damage_absorb:SetValue(damage_absorb)

	if show_heal_absorb then
		overlay.heal_absorb:SetMinMaxValues(0, max_health)
		overlay.heal_absorb:SetValue(heal_absorb)
		overlay.heal_absorb:Show()
	else
		overlay.heal_absorb:SetMinMaxValues(0, 1)
		overlay.heal_absorb:SetValue(0)
		overlay.heal_absorb:Hide()
	end

	local overabsorb_host = overlay.overabsorb_host
	if show_overabsorb and has_clamp_bool and overabsorb_host.SetAlphaFromBoolean then
		overabsorb_host:Show()
		overabsorb_host:SetAlphaFromBoolean(damage_absorb_clamped, 1, 0)
	else
		overabsorb_host:Hide()
	end

	show_overlay(overlay)
	return true
end

function PitBull4_VisualHeal:UNIT_HEAL_PREDICTION(_, unit)
	unit = SafeString(unit)
	if not unit then return end
	self:UpdateForUnitID(unit)
end

function PitBull4_VisualHeal:ClearFrame(frame)
	local overlay = frame.VisualHeal
	if not overlay then
		return false
	end

	overlay.incoming_my:SetMinMaxValues(0, 1)
	overlay.incoming_my:SetValue(0)
	overlay.incoming_other:SetMinMaxValues(0, 1)
	overlay.incoming_other:SetValue(0)
	overlay.damage_absorb:SetMinMaxValues(0, 1)
	overlay.damage_absorb:SetValue(0)
	overlay.heal_absorb:SetMinMaxValues(0, 1)
	overlay.heal_absorb:SetValue(0)
	overlay.overabsorb_host:Hide()

	if overlay.shown then
		overlay.shown = false
		overlay.clip:Hide()
		overlay.unclipped:Hide()
		return true
	end

	return false
end

PitBull4_VisualHeal.OnHide = PitBull4_VisualHeal.ClearFrame

PitBull4_VisualHeal:SetColorOptionsFunction(function(self)
	local function get(info)
		return unpack(self.db.profile.global[info[#info]])
	end
	local function set(info, r, g, b, a)
		local color = self.db.profile.global[info[#info]]
		color[1], color[2], color[3], color[4] = r, g, b, a
		self:UpdateAll()
	end
	return 'incoming_color', {
		type = 'color',
		name = L["Incoming color"],
		desc = L["The color of the bar that shows incoming heals from other players."],
		get = get,
		set = set,
		hasAlpha = true,
		width = 'double',
	},
	'outgoing_color', {
		type = 'color',
		name = L["Outgoing color (no overheal)"],
		desc = L["The color of the bar that shows your own heals, when no overhealing is due."],
		get = get,
		set = set,
		hasAlpha = true,
		width = 'double',
	},
	'outgoing_color_overheal', {
		type = 'color',
		name = L["Outgoing color (overheal)"],
		desc = L["The color of the bar that shows your own heals, when full overhealing is due."],
		get = get,
		set = set,
		hasAlpha = true,
		width = 'double',
	},
	'absorb_color', {
		type = 'color',
		name = L["Absorb color"],
		desc = L["The color of the bar that shows absorption shields."],
		get = get,
		set = set,
		hasAlpha = true,
		width = 'double',
	},
	'heal_absorb_color', {
		type = 'color',
		name = L["Heal absorb color"],
		desc = L["The color of the bar that shows healing absorption debuffs."],
		get = get,
		set = set,
		hasAlpha = true,
		width = 'double',
	},
	'auto_luminance', {
		type = 'toggle',
		name = L["Auto-luminance"],
		desc = L["Automatically adjust the luminance of the color of the outgoing heal bar to max."],
		get = function(info)
			return self.db.profile.global.auto_luminance
		end,
		set = function(info, value)
			self.db.profile.global.auto_luminance = value
			self:UpdateAll()
		end,
		width = 'double',
	},
	function(info)
		self.db.profile.global.incoming_color = { 0.4, 0.6, 0.4, 0.75 }
		self.db.profile.global.outgoing_color = { 0, 1, 0, 1 }
		self.db.profile.global.outgoing_color_overheal = { 1, 0, 0, 0.65 }
		self.db.profile.global.absorb_color = { 0.4, 0.258, 0.619, 1 }
		self.db.profile.global.heal_absorb_color = { 0.8, 0.15, 0.15, 0.75 }
		self.db.profile.global.auto_luminance = true
	end
end)

PitBull4_VisualHeal:SetLayoutOptionsFunction(function(self)
	local function disabled(info)
		return not PitBull4.Options.GetLayoutDB(self).enabled
	end

	return 'show_overheal', {
		type = 'toggle',
		name = L["Show overheals"],
		desc = L["Show overheals past the end of the health bar."],
		get = function(info)
			return PitBull4.Options.GetLayoutDB(self).show_overheal
		end,
		set = function(info, value)
			PitBull4.Options.GetLayoutDB(self).show_overheal = value
			self:UpdateAll()
		end,
		disabled = disabled,
	}, 'show_overabsorb', {
		type = 'toggle',
		name = L["Show overabsorb"],
		desc = L["Show absorb past the end of the health bar."],
		get = function(info)
			return PitBull4.Options.GetLayoutDB(self).show_overabsorb
		end,
		set = function(info, value)
			PitBull4.Options.GetLayoutDB(self).show_overabsorb = value
			self:UpdateAll()
		end,
		hidden = not (UnitGetTotalAbsorbs or CreateUnitHealPredictionCalculator),
		disabled = disabled,
	}, 'show_heal_absorb', {
		type = 'toggle',
		name = L["Show heal absorbs"],
		desc = L["Show healing absorption debuffs on the health bar."],
		get = function(info)
			return PitBull4.Options.GetLayoutDB(self).show_heal_absorb
		end,
		set = function(info, value)
			PitBull4.Options.GetLayoutDB(self).show_heal_absorb = value
			self:UpdateAll()
		end,
		hidden = not (UnitGetTotalHealAbsorbs or CreateUnitHealPredictionCalculator),
		disabled = disabled,
	}
end)
