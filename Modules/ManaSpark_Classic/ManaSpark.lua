local _G = _G

local player_class = UnitClassBase("player")
if player_class == "WARRIOR" or player_class == "ROGUE" then
	return
end

local PitBull4 = _G.PitBull4
local L = PitBull4.L
local IsValueAccessible = PitBull4.Compat.IsValueAccessible
local IsTableAccessible = PitBull4.Compat.IsTableAccessible
local SafeNumber = PitBull4.Utils.SafeNumber
local SafeEqual = PitBull4.Utils.SafeEqual

local PitBull4_ManaSpark = PitBull4:NewModule("ManaSpark")

PitBull4_ManaSpark:SetModuleType("custom")
PitBull4_ManaSpark:SetName(L["Mana spark"])
PitBull4_ManaSpark:SetDescription(L["Show the spellcasting five-second rule."])
PitBull4_ManaSpark:SetDefaults({
	show_ticks = true,
})

local UnitPower = _G.UnitPower
local UnitPowerMax = _G.UnitPowerMax
local UnitPowerType = _G.UnitPowerType
local GetTime = _G.GetTime
local CreateFrame = _G.CreateFrame
local type = _G.type

local GetSpellPowerCost = (_G.C_Spell and _G.C_Spell.GetSpellPowerCost) or _G.GetSpellPowerCost
local C_DurationUtil = _G.C_DurationUtil
local Enum = _G.Enum

local SPELL_POWER_MANA = Enum and Enum.PowerType and Enum.PowerType.Mana or 0
local INTERP_IMMEDIATE = Enum and Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.Immediate or 0
local DIR_ELAPSED = Enum and Enum.StatusBarTimerDirection and Enum.StatusBarTimerDirection.ElapsedTime or 0

local MANA_REGEN_TIME = 5
local MANA_TICK_TIME = 2
local SPARK_TEXTURE = [[Interface\CastingBar\UI-CastingBar-Spark]]
local FILL_TEXTURE = [[Interface\Buttons\WHITE8x8]]

local dur = C_DurationUtil and C_DurationUtil.CreateDuration and C_DurationUtil.CreateDuration() or nil
local has_duration_api = dur ~= nil and dur.SetTimeFromStart ~= nil

local anim_frame = CreateFrame("Frame")
local sweep_timer = anim_frame:CreateAnimationGroup()
local sweep_span = sweep_timer:CreateAnimation("Animation")

-- Fallback OnUpdate driver, used only on clients without native StatusBar:SetTimerDuration.
local fallback_frame = CreateFrame("Frame")
fallback_frame:Hide()

local statusbar_pool = {}

local sweep_start = nil
local sweep_len = nil
local sweep_end = nil
local in_window = false
local regen_seen = false
local current_mana = nil
local last_mana_lost = 0

local function is_mana_full()
	local cur = SafeNumber(UnitPower("player", SPELL_POWER_MANA))
	local max_val = SafeNumber(UnitPowerMax("player", SPELL_POWER_MANA))
	if cur ~= nil and max_val ~= nil and max_val > 0 then
		return cur >= max_val
	end
	return false
end

local function costs_mana(spell_id)
	if not GetSpellPowerCost or spell_id == nil or not IsValueAccessible(spell_id) then
		return false
	end
	local costs = GetSpellPowerCost(spell_id)
	if not costs or not IsTableAccessible(costs) then
		return false
	end
	for i = 1, #costs do
		local entry = costs[i]
		if entry and IsTableAccessible(entry) then
			local power_type = entry.type
			if IsValueAccessible(power_type) and power_type == SPELL_POWER_MANA then
				local cost = entry.cost
				if not IsValueAccessible(cost) then
					return true
				end
				if type(cost) == "number" and cost > 0 then
					return true
				end
			end
		end
	end
	return false
end

local function any_frame_wants_ticks()
	for frame in PitBull4:IterateFramesForUnitID("player") do
		local db = PitBull4_ManaSpark:GetLayoutDB(frame)
		if db and db.enabled and db.show_ticks then
			return true
		end
	end
	return false
end

local function acquire_spark(parent)
	local spark = statusbar_pool[#statusbar_pool]
	if spark then
		statusbar_pool[#statusbar_pool] = nil
		spark:SetParent(parent)
		return spark
	end

	spark = CreateFrame("StatusBar", nil, parent)
	spark:SetStatusBarTexture(FILL_TEXTURE)
	local fill_tex = spark:GetStatusBarTexture()
	if fill_tex then
		fill_tex:SetAlpha(0)
	end
	spark:SetMinMaxValues(0, 1)
	spark:SetValue(0)
	spark:Hide()

	local texture = spark:CreateTexture(nil, "OVERLAY", nil, 1)
	texture:SetTexture(SPARK_TEXTURE)
	texture:SetVertexColor(1, 1, 1, 0.6)
	texture:SetBlendMode("ADD")
	spark.texture = texture

	return spark
end

local function layout_spark(spark, bar)
	local vert = bar:GetOrientation() == "VERTICAL"
	local rev = bar:GetReverse() and true or false
	local dim = vert and SafeNumber(bar:GetWidth(), 0) or SafeNumber(bar:GetHeight(), 0)
	local pad = dim > 0 and (dim * 0.5) or 6

	if spark._bar == bar and spark._vert == vert and spark._rev == rev and spark._pad == pad then
		return
	end

	spark._bar = bar
	spark._vert = vert
	spark._rev = rev
	spark._pad = pad

	spark:ClearAllPoints()
	spark:SetAllPoints(bar)
	spark:SetOrientation(vert and "VERTICAL" or "HORIZONTAL")
	if spark.SetReverseFill then
		spark:SetReverseFill(rev)
	end

	local fill_tex = spark:GetStatusBarTexture()
	local texture = spark.texture
	texture:ClearAllPoints()
	if vert then
		texture:SetTexCoord(1, 0, 0, 0, 1, 1, 0, 1)
		texture:SetPoint("LEFT", fill_tex, rev and "BOTTOMLEFT" or "TOPLEFT", -pad, 0)
		texture:SetPoint("RIGHT", fill_tex, rev and "BOTTOMRIGHT" or "TOPRIGHT", pad, 0)
		texture:SetHeight(20)
	else
		texture:SetTexCoord(0, 0, 0, 1, 1, 0, 1, 1)
		texture:SetPoint("TOP", fill_tex, rev and "TOPLEFT" or "TOPRIGHT", 0, pad)
		texture:SetPoint("BOTTOM", fill_tex, rev and "BOTTOMLEFT" or "BOTTOMRIGHT", 0, -pad)
		texture:SetWidth(20)
	end
end

local function go_idle()
	sweep_timer:Stop()
	fallback_frame:Hide()
	sweep_start = nil
	sweep_len = nil
	sweep_end = nil
	in_window = false
	regen_seen = false
	PitBull4_ManaSpark:UpdateForUnitID("player")
end

local function start_sweep(len, start_time)
	local now = GetTime()
	if not start_time or start_time + len <= now then
		start_time = now
	end
	sweep_start = start_time
	sweep_len = len
	sweep_end = start_time + len

	if has_duration_api then
		dur:SetTimeFromStart(start_time, len)
	else
		fallback_frame:Show()
	end

	sweep_timer:Stop()
	sweep_span:SetDuration(sweep_end - now)
	sweep_timer:Play()

	PitBull4_ManaSpark:UpdateForUnitID("player")
end

sweep_timer:SetScript("OnFinished", function()
	if is_mana_full() then
		go_idle()
		return
	end
	if any_frame_wants_ticks() and (in_window or regen_seen) then
		in_window = false
		regen_seen = false
		start_sweep(MANA_TICK_TIME, sweep_end)
	else
		go_idle()
	end
end)

fallback_frame:SetScript("OnUpdate", function()
	if not sweep_end then
		fallback_frame:Hide()
		return
	end
	PitBull4_ManaSpark:UpdateForUnitID("player")
end)

function PitBull4_ManaSpark:OnEnable()
	self:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", nil, "player")
	self:RegisterUnitEvent("UNIT_POWER_UPDATE", nil, "player")
	self:RegisterUnitEvent("UNIT_MAXPOWER", nil, "player")
	self:RegisterUnitEvent("UNIT_DISPLAYPOWER", nil, "player")
	self:RegisterEvent("PLAYER_ENTERING_WORLD", "RefreshPlayer")
	self:RegisterEvent("PLAYER_REGEN_ENABLED", "RefreshPlayer")

	current_mana = SafeNumber(UnitPower("player", SPELL_POWER_MANA))
end

function PitBull4_ManaSpark:OnDisable()
	go_idle()
	current_mana = nil
	last_mana_lost = 0
end

function PitBull4_ManaSpark:UpdateFrame(frame)
	if frame.unit ~= "player" then
		return self:ClearFrame(frame)
	end

	local bar = frame.DruidManaBar
	if not bar then
		bar = frame.PowerBar
		local power_type = SafeNumber(UnitPowerType("player"))
		if not bar or power_type ~= SPELL_POWER_MANA then
			return self:ClearFrame(frame)
		end
	end

	if not sweep_end or is_mana_full() then
		return self:ClearFrame(frame)
	end

	local db = self:GetLayoutDB(frame)
	if not in_window and not (db and db.show_ticks) then
		return self:ClearFrame(frame)
	end

	local spark = frame.ManaSpark
	if not spark then
		spark = acquire_spark(frame.overlay)
		frame.ManaSpark = spark
	end

	layout_spark(spark, bar)

	if has_duration_api and spark.SetTimerDuration then
		if spark._armed_start ~= sweep_start or spark._armed_len ~= sweep_len or not spark:IsShown() then
			spark:Show()
			spark:SetTimerDuration(dur, INTERP_IMMEDIATE, DIR_ELAPSED)
			spark._armed_start = sweep_start
			spark._armed_len = sweep_len
		end
	else
		local progress = (GetTime() - sweep_start) / sweep_len
		if progress < 0 then
			progress = 0
		elseif progress > 1 then
			progress = 1
		end
		spark:SetMinMaxValues(0, 1)
		spark:SetValue(progress)
		spark:Show()
		if not fallback_frame:IsShown() then
			fallback_frame:Show()
		end
	end

	return false
end

function PitBull4_ManaSpark:ClearFrame(frame)
	local spark = frame.ManaSpark
	if not spark then
		return false
	end

	spark:Hide()
	spark:ClearAllPoints()
	spark._bar = nil
	spark._vert = nil
	spark._rev = nil
	spark._pad = nil
	spark._armed_start = nil
	spark._armed_len = nil
	statusbar_pool[#statusbar_pool + 1] = spark
	frame.ManaSpark = nil
	return false
end

PitBull4_ManaSpark.OnHide = PitBull4_ManaSpark.ClearFrame

function PitBull4_ManaSpark:RefreshPlayer()
	current_mana = SafeNumber(UnitPower("player", SPELL_POWER_MANA))
	if sweep_end and not in_window and is_mana_full() then
		go_idle()
	else
		self:UpdateForUnitID("player")
	end
end

function PitBull4_ManaSpark:UNIT_DISPLAYPOWER(_, unit)
	if not SafeEqual(unit, "player") then
		return
	end
	self:UpdateForUnitID("player")
end

function PitBull4_ManaSpark:UNIT_MAXPOWER(_, unit)
	if not SafeEqual(unit, "player") then
		return
	end
	current_mana = SafeNumber(UnitPower("player", SPELL_POWER_MANA))
	self:UpdateForUnitID("player")
end

function PitBull4_ManaSpark:UNIT_POWER_UPDATE(_, unit, power_type)
	if not SafeEqual(unit, "player") or not SafeEqual(power_type, "MANA") then
		return
	end

	local new_mana = SafeNumber(UnitPower("player", SPELL_POWER_MANA))
	if new_mana ~= nil then
		if current_mana ~= nil and new_mana < current_mana then
			last_mana_lost = GetTime()
		end
		current_mana = new_mana
	else
		current_mana = nil
	end

	if not in_window then
		if is_mana_full() then
			if sweep_end then
				go_idle()
			end
			return
		end
		if any_frame_wants_ticks() then
			if sweep_end then
				regen_seen = true
			else
				start_sweep(MANA_TICK_TIME)
			end
		end
	end
end

function PitBull4_ManaSpark:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, spell_id)
	if not SafeEqual(unit, "player") then
		return
	end

	local now = GetTime()
	if costs_mana(spell_id) or (last_mana_lost > 0 and now - last_mana_lost < 0.5) then
		last_mana_lost = 0
		in_window = true
		regen_seen = false
		start_sweep(MANA_REGEN_TIME, now)
	end
end

PitBull4_ManaSpark:SetLayoutOptionsFunction(function(self)
	local function disabled(info)
		return not PitBull4.Options.GetLayoutDB(self).enabled
	end

	return "show_ticks", {
		type = "toggle",
		name = L["Show regen ticks"],
		desc = L["Show two-second mana regeneration ticks after the five-second rule."],
		get = function(info)
			return PitBull4.Options.GetLayoutDB(self).show_ticks
		end,
		set = function(info, value)
			PitBull4.Options.GetLayoutDB(self).show_ticks = value
			PitBull4.Options.UpdateFrames()
		end,
		disabled = disabled,
	}
end)
