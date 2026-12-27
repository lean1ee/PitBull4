local _G = _G

local player_class = UnitClassBase("player")
if player_class ~= "DRUID" and player_class ~= "ROGUE" then
	return
end

local PitBull4 = _G.PitBull4
local L = PitBull4.L
local SafeNumber = PitBull4.Utils.SafeNumber
local SafeEqual = PitBull4.Utils.SafeEqual

local PitBull4_EnergySpark = PitBull4:NewModule("EnergySpark")

PitBull4_EnergySpark:SetModuleType("custom")
PitBull4_EnergySpark:SetName(L["Energy Spark"])
PitBull4_EnergySpark:SetDescription(L["Show the energy regen tick timer."])
PitBull4_EnergySpark:SetDefaults({
	always_show = false,
})

local UnitPower = _G.UnitPower
local UnitPowerMax = _G.UnitPowerMax
local UnitPowerType = _G.UnitPowerType
local InCombatLockdown = _G.InCombatLockdown
local GetTime = _G.GetTime
local CreateFrame = _G.CreateFrame
local floor = math.floor

local C_DurationUtil = _G.C_DurationUtil
local Enum = _G.Enum

local SPELL_POWER_ENERGY = Enum and Enum.PowerType and Enum.PowerType.Energy or 3
local INTERP_IMMEDIATE = Enum and Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.Immediate or 0
local DIR_ELAPSED = Enum and Enum.StatusBarTimerDirection and Enum.StatusBarTimerDirection.ElapsedTime or 0

local ENERGY_REGEN_TIME = 2.0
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
local sweep_end = nil
local last_tick_time = 0
local current_energy = nil

local function is_energy_full()
	local cur = SafeNumber(UnitPower("player", SPELL_POWER_ENERGY))
	local max_val = SafeNumber(UnitPowerMax("player", SPELL_POWER_ENERGY))
	if cur ~= nil and max_val ~= nil and max_val > 0 then
		return cur >= max_val
	end
	return false
end

local function is_energy_power_type()
	local power_type = SafeNumber(UnitPowerType("player"))
	if power_type == nil then
		return player_class == "ROGUE"
	end
	return power_type == SPELL_POWER_ENERGY
end

local function any_frame_always_show()
	for frame in PitBull4:IterateFramesForUnitID("player") do
		local db = PitBull4_EnergySpark:GetLayoutDB(frame)
		if db and db.enabled and db.always_show then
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
	sweep_end = nil
	PitBull4_EnergySpark:UpdateForUnitID("player")
end

local function start_sweep(start_time)
	local now = GetTime()
	if not start_time or start_time + ENERGY_REGEN_TIME <= now then
		start_time = now
	end
	sweep_start = start_time
	sweep_end = start_time + ENERGY_REGEN_TIME
	last_tick_time = start_time

	if has_duration_api then
		dur:SetTimeFromStart(start_time, ENERGY_REGEN_TIME)
	else
		fallback_frame:Show()
	end

	sweep_timer:Stop()
	sweep_span:SetDuration(sweep_end - now)
	sweep_timer:Play()

	PitBull4_EnergySpark:UpdateForUnitID("player")
end

local function resume_phase_if_needed()
	if sweep_end or last_tick_time <= 0 or not is_energy_power_type() then
		return
	end
	if InCombatLockdown() or not is_energy_full() or any_frame_always_show() then
		local now = GetTime()
		local cycles = floor((now - last_tick_time) / ENERGY_REGEN_TIME)
		local projected = last_tick_time + cycles * ENERGY_REGEN_TIME
		start_sweep(projected)
	end
end

sweep_timer:SetScript("OnFinished", function()
	if not is_energy_power_type() then
		go_idle()
		return
	end
	if InCombatLockdown() or not is_energy_full() or any_frame_always_show() then
		start_sweep(sweep_end)
	else
		go_idle()
	end
end)

fallback_frame:SetScript("OnUpdate", function()
	if not sweep_end then
		fallback_frame:Hide()
		return
	end
	PitBull4_EnergySpark:UpdateForUnitID("player")
end)

function PitBull4_EnergySpark:OnEnable()
	self:RegisterUnitEvent("UNIT_POWER_UPDATE", nil, "player")
	self:RegisterUnitEvent("UNIT_MAXPOWER", nil, "player")
	self:RegisterUnitEvent("UNIT_DISPLAYPOWER", nil, "player")
	self:RegisterEvent("PLAYER_REGEN_DISABLED", "RefreshPlayer")
	self:RegisterEvent("PLAYER_REGEN_ENABLED", "RefreshPlayer")
	self:RegisterEvent("PLAYER_ENTERING_WORLD", "RefreshPlayer")

	current_energy = SafeNumber(UnitPower("player", SPELL_POWER_ENERGY))
end

function PitBull4_EnergySpark:OnDisable()
	go_idle()
	last_tick_time = 0
	current_energy = nil
end

function PitBull4_EnergySpark:UpdateFrame(frame)
	if frame.unit ~= "player" then
		return self:ClearFrame(frame)
	end

	local bar = frame.PowerBar
	if not bar or not is_energy_power_type() then
		return self:ClearFrame(frame)
	end

	if not sweep_end then
		return self:ClearFrame(frame)
	end

	local db = self:GetLayoutDB(frame)
	local always_show = db and db.always_show
	if not always_show and not InCombatLockdown() and is_energy_full() then
		return self:ClearFrame(frame)
	end

	local spark = frame.EnergySpark
	if not spark then
		spark = acquire_spark(frame.overlay)
		frame.EnergySpark = spark
	end

	layout_spark(spark, bar)

	if has_duration_api and spark.SetTimerDuration then
		if spark._armed_start ~= sweep_start or not spark:IsShown() then
			spark:Show()
			spark:SetTimerDuration(dur, INTERP_IMMEDIATE, DIR_ELAPSED)
			spark._armed_start = sweep_start
		end
	else
		local progress = (GetTime() - sweep_start) / ENERGY_REGEN_TIME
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

function PitBull4_EnergySpark:ClearFrame(frame)
	local spark = frame.EnergySpark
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
	statusbar_pool[#statusbar_pool + 1] = spark
	frame.EnergySpark = nil
	return false
end

PitBull4_EnergySpark.OnHide = PitBull4_EnergySpark.ClearFrame

function PitBull4_EnergySpark:RefreshPlayer()
	current_energy = SafeNumber(UnitPower("player", SPELL_POWER_ENERGY))
	if not is_energy_power_type() then
		if sweep_end then
			go_idle()
		else
			self:UpdateForUnitID("player")
		end
		return
	end
	if not sweep_end then
		resume_phase_if_needed()
	end
	self:UpdateForUnitID("player")
end

function PitBull4_EnergySpark:UNIT_DISPLAYPOWER(_, unit)
	if not SafeEqual(unit, "player") then
		return
	end
	self:RefreshPlayer()
end

function PitBull4_EnergySpark:UNIT_MAXPOWER(_, unit)
	if not SafeEqual(unit, "player") then
		return
	end
	current_energy = SafeNumber(UnitPower("player", SPELL_POWER_ENERGY))
	self:UpdateForUnitID("player")
end

function PitBull4_EnergySpark:UNIT_POWER_UPDATE(_, unit, power_type)
	if not SafeEqual(unit, "player") or not SafeEqual(power_type, "ENERGY") then
		return
	end

	local new_energy = SafeNumber(UnitPower("player", SPELL_POWER_ENERGY))
	if new_energy ~= nil then
		local prev_energy = current_energy
		current_energy = new_energy
		if prev_energy ~= nil and new_energy > prev_energy then
			start_sweep(GetTime())
		elseif not sweep_end and not is_energy_full() then
			start_sweep(GetTime())
		end
	else
		-- Energy is a secret value in combat; start a 2s sweep if idle without resetting mid-sweep.
		current_energy = nil
		if not sweep_end then
			start_sweep(GetTime())
		end
	end
end

PitBull4_EnergySpark:SetLayoutOptionsFunction(function(self)
	local function disabled(info)
		return not PitBull4.Options.GetLayoutDB(self).enabled
	end

	return "always_show", {
		type = "toggle",
		name = L["Show when full"],
		desc = L["Show tick timer while at maximum energy."],
		get = function(info)
			return PitBull4.Options.GetLayoutDB(self).always_show
		end,
		set = function(info, value)
			PitBull4.Options.GetLayoutDB(self).always_show = value
			if value then
				resume_phase_if_needed()
			end
			PitBull4.Options.UpdateFrames()
		end,
		disabled = disabled,
	}
end)
