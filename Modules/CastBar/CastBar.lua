
local PitBull4 = _G.PitBull4
local L = PitBull4.L

local EXAMPLE_VALUE = 0.4
local EXAMPLE_ICON = 136222 -- Spell_Shadow_Teleport
local TEMP_ICON = 136235
local FALLBACK_ICON = 136243
local SECRET_TIME_STEP = 0.05

local PitBull4_CastBar = PitBull4:NewModule("CastBar")

PitBull4_CastBar:SetModuleType("bar")
PitBull4_CastBar:SetName(L["Cast bar"])
PitBull4_CastBar:SetDescription(L["Show a cast bar."])
PitBull4_CastBar:SetDefaults({
	size = 1,
	position = 10,
	show_icon = true,
	auto_hide = false,
	idle_background = false,
	show_kick_marker = true,
},{
	casting_interruptible_color = { 1, 0.7, 0 },
	casting_uninterruptible_color = { 1, 222/255, 144/255},
	casting_complete_color = { 0, 1, 0 },
	casting_failed_color = { 1, 0, 0 },
	channel_interruptible_color = { 0, 0, 1 },
	channel_uninterruptible_color = { 96/255, 180/255, 211/255 },
})

local BaseUpdateFrame = PitBull4_CastBar.UpdateFrame
local BaseClearFrame = PitBull4_CastBar.ClearFrame
local BaseOnHide = PitBull4_CastBar.OnHide

local cast_data = {}
PitBull4_CastBar.cast_data = cast_data

local Compat = PitBull4.Compat
local IsValueAccessible = Compat.IsValueAccessible
local SafeValue = PitBull4.Utils.SafeValue
local SafeGUID = PitBull4.Utils.SafeGUID
local SafeString = PitBull4.Utils.SafeString
local SafeEqual = PitBull4.Utils.SafeEqual
local SafeNumber = PitBull4.Utils.SafeNumber
local SafeBoolean = PitBull4.Utils.SafeBoolean

local C_Secrets = _G.C_Secrets
local ShouldUnitSpellCastingBeSecret = C_Secrets and C_Secrets.ShouldUnitSpellCastingBeSecret
local C_CurveUtil = _G.C_CurveUtil
local EvaluateColorValueFromBoolean = C_CurveUtil and C_CurveUtil.EvaluateColorValueFromBoolean
local C_Spell = _G.C_Spell
local GetSpellCooldownDuration = C_Spell and C_Spell.GetSpellCooldownDuration
local C_SpellBook = _G.C_SpellBook
local IsSpellKnownOrInSpellBook = C_SpellBook and C_SpellBook.IsSpellKnownOrInSpellBook
local C_Texture = _G.C_Texture
local C_Timer = _G.C_Timer
local Enum = _G.Enum

local UnitCastingInfo = _G.UnitCastingInfo
local UnitChannelInfo = _G.UnitChannelInfo
local UnitCastingDuration = _G.UnitCastingDuration
local UnitChannelDuration = _G.UnitChannelDuration
local UnitEmpoweredChannelDuration = _G.UnitEmpoweredChannelDuration
local UnitClassBase = _G.UnitClassBase
local UnitClass = _G.UnitClass
local GetShapeshiftForm = _G.GetShapeshiftForm
local GetShapeshiftFormID = _G.GetShapeshiftFormID
local IsSpellKnown = _G.IsSpellKnown
local IsPlayerSpell = _G.IsPlayerSpell

local function unit_casting_is_secret(unit)
	if not ShouldUnitSpellCastingBeSecret then
		return false
	end

	return SafeBoolean(ShouldUnitSpellCastingBeSecret(unit), false)
end

local function safe_compare_temp_icon(icon, temp_icon)
	return SafeEqual(icon, temp_icon)
end

local function safe_cast_time_seconds(value)
	local number = SafeNumber(value, nil)
	return number and number * 0.001 or nil
end

local function safe_interruptible(uninterruptible)
	local value = SafeBoolean(uninterruptible, nil)
	return value == nil or not value
end

local function safe_cast_id_equal(a, b)
	return a ~= nil and b ~= nil and SafeEqual(a, b)
end

local function SafeUnitToken(unit)
	if type(unit) == "string" and unit ~= "" then
		return unit
	end
	return nil
end

local function GetCastKeyForFrame(frame)
	local best_unit = SafeUnitToken(frame.best_unit)
	local unit = SafeUnitToken(frame.unit)
	if best_unit and unit and unit:find("target", 1, true) == 1 then
		return best_unit .. unit
	end
	return best_unit or unit
end

local function is_kick_unit(unit)
	return unit == "target" or unit == "focus"
end

local function get_unit_cast_duration(unit, is_channel, is_empowered, include_hold)
	if not unit then
		return nil, false
	end
	if is_channel then
		if is_empowered and UnitEmpoweredChannelDuration then
			local dur = include_hold and UnitEmpoweredChannelDuration(unit, true) or UnitEmpoweredChannelDuration(unit)
			if dur then
				return dur, true
			end
		end
		if UnitChannelDuration then
			return UnitChannelDuration(unit), false
		end
		return nil, false
	end
	if UnitCastingDuration then
		return UnitCastingDuration(unit), false
	end
	return nil, false
end

--------------------------------------------------------------------------------
-- Player active interrupt detection (modeled on EllesmereUI_Kick.lua)
--------------------------------------------------------------------------------

local WARRIOR_STANCE = { BATTLE = 1, DEFENSIVE = 2, BERSERKER = 3 }
local DRUID_FORM_ID = { BEAR = 5, DIRE_BEAR = 8 }

local FOREVER_KICKS_BY_CLASS = {
	WARRIOR = {
		{ 72, 1671, 1672, stances = { WARRIOR_STANCE.BATTLE, WARRIOR_STANCE.DEFENSIVE } }, -- Shield Bash
		{ 6552, 6554, stances = { WARRIOR_STANCE.BERSERKER } }, -- Pummel
	},
	ROGUE = { { 1766, 1767, 1768, 1769 } }, -- Kick
	MAGE = { { 2139 } }, -- Counterspell
	SHAMAN = { { 8042, 8044, 8045, 8046, 10412, 10413, 10414 } }, -- Earth Shock
	PRIEST = { { 15487 } }, -- Silence
	WARLOCK = { { 19244, 19647 } }, -- Spell Lock (Felhunter)
	DRUID = {
		{ 16979, formIds = { DRUID_FORM_ID.BEAR, DRUID_FORM_ID.DIRE_BEAR } }, -- Feral Charge
	},
}

local RETAIL_KICKS_BY_CLASS = {
	ROGUE = { 1766 }, -- Kick
	MAGE = { 2139 }, -- Counterspell
	WARRIOR = { 386071, 6552 }, -- Disrupting Shout, Pummel
	PRIEST = { 15487 }, -- Silence
	WARLOCK = { 89766, 19647, 119910, 119914, 132409 }, -- Axe Toss, Spell Lock, Command Demon, Grimoire of Sacrifice
	DEATHKNIGHT = { 47528 }, -- Mind Freeze
	SHAMAN = { 57994 }, -- Wind Shear
	DRUID = { 78675, 106839 }, -- Solar Beam, Skull Bash
	PALADIN = { 31935, 96231 }, -- Avenger's Shield, Rebuke
	MONK = { 116705 }, -- Spear Hand Strike
	HUNTER = { 187707, 147362 }, -- Muzzle, Counter Shot
	DEMONHUNTER = { 183752 }, -- Disrupt
	EVOKER = { 351338 }, -- Quell
}

local active_kick_spell = nil

local function in_list(list, value)
	for i = 1, #list do
		if list[i] == value then
			return true
		end
	end
	return false
end

local function kick_group_form_ok(group)
	if group.stances and GetShapeshiftForm then
		return in_list(group.stances, GetShapeshiftForm())
	end
	if group.formIds and GetShapeshiftFormID then
		return in_list(group.formIds, GetShapeshiftFormID())
	end
	return true
end

local function kick_bank(spell_id)
	if IsSpellKnownOrInSpellBook then
		local pet_bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Pet
		if pet_bank and IsSpellKnownOrInSpellBook(spell_id, pet_bank) then
			return "pet"
		end
		if IsSpellKnownOrInSpellBook(spell_id) then
			return "player"
		end
		return nil
	end
	if IsSpellKnown and IsSpellKnown(spell_id, true) then
		return "pet"
	end
	if IsPlayerSpell and IsPlayerSpell(spell_id) then
		return "player"
	end
	if IsSpellKnown and IsSpellKnown(spell_id) then
		return "player"
	end
	return nil
end

local function get_player_class()
	if UnitClassBase then
		return UnitClassBase("player")
	end
	if UnitClass then
		local _, class_token = UnitClass("player")
		return class_token
	end
	return nil
end

local function refresh_kick_ability()
	local player_class = get_player_class()
	local kicks = (Compat.IsForever or Compat.IsEra) and FOREVER_KICKS_BY_CLASS or RETAIL_KICKS_BY_CLASS
	local class_kicks = player_class and kicks[player_class] or nil
	active_kick_spell = nil
	if not class_kicks then
		return
	end
	local pet_hit, player_hit
	for i = 1, #class_kicks do
		local entry = class_kicks[i]
		local is_group = type(entry) == "table"
		if not is_group or kick_group_form_ok(entry) then
			local count = is_group and #entry or 1
			for j = 1, count do
				local spell_id = is_group and entry[j] or entry
				local bank = kick_bank(spell_id)
				if bank == "pet" then
					pet_hit = spell_id
				elseif bank == "player" then
					player_hit = spell_id
				end
			end
		end
	end
	active_kick_spell = pet_hit or player_hit
end

--------------------------------------------------------------------------------
-- Native secret-cast overlay & kick-readiness marker
--------------------------------------------------------------------------------

local secret_overlays = setmetatable({}, { __mode = "k" })
local kick_markers = setmetatable({}, { __mode = "k" })
local active_kick_bars = {}
local active_kick_count = 0
local kick_ticker = nil

local function disable_pixel_snap(tex)
	if tex and tex.SetSnapToPixelGrid then
		tex:SetSnapToPixelGrid(false)
		tex:SetTexelSnappingBias(0)
	end
end

local function hide_kick_marker(bar)
	local km = kick_markers[bar]
	if km then
		km.clip:Hide()
		km.positioner:Hide()
		km.marker:Hide()
		km.tick:SetAlpha(0)
		km.unit = nil
		km.not_interruptible = false
		km.is_channel = false
		km.is_empowered = false
	end
	if active_kick_bars[bar] then
		active_kick_bars[bar] = nil
		active_kick_count = active_kick_count - 1
		if active_kick_count <= 0 then
			active_kick_count = 0
			wipe(active_kick_bars)
			PitBull4_CastBar:_StopKickWatcher()
		end
	end
end

local function apply_kick_alpha(km, interrupt_cd)
	if interrupt_cd and interrupt_cd.IsZero and EvaluateColorValueFromBoolean then
		local interruptible = EvaluateColorValueFromBoolean(km.not_interruptible, 0, 1)
		local kick_ready = interrupt_cd:IsZero()
		local alpha = EvaluateColorValueFromBoolean(kick_ready, 0, interruptible)
		km.tick:SetAlpha(alpha)
	else
		km.tick:SetAlpha(0)
	end
end

local function refresh_kick_marker(bar)
	local km = kick_markers[bar]
	if not km or not km.clip:IsShown() then
		return
	end
	if not active_kick_spell or not GetSpellCooldownDuration or not km.unit then
		hide_kick_marker(bar)
		return
	end
	local interrupt_cd = GetSpellCooldownDuration(active_kick_spell)
	if not interrupt_cd then
		return
	end
	local cast_dur = get_unit_cast_duration(km.unit, km.is_channel, km.is_empowered, true)
	if not cast_dur then
		return
	end
	km.positioner:SetValue(cast_dur:GetElapsedDuration())
	km.marker:SetValue(interrupt_cd:GetRemainingDuration())
	apply_kick_alpha(km, interrupt_cd)
end

local function ensure_kick_marker(bar)
	local km = kick_markers[bar]
	if km then
		return km
	end
	local clip = CreateFrame("Frame", nil, bar)
	clip:EnableMouse(false)
	clip:SetClipsChildren(true)
	clip:Hide()

	local positioner = CreateFrame("StatusBar", nil, clip)
	positioner:EnableMouse(false)
	positioner:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
	local pos_tex = positioner:GetStatusBarTexture()
	pos_tex:SetAlpha(0)
	disable_pixel_snap(pos_tex)
	positioner:SetPoint("CENTER", clip)
	positioner:Hide()

	local marker = CreateFrame("StatusBar", nil, clip)
	marker:EnableMouse(false)
	marker:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
	local mk_tex = marker:GetStatusBarTexture()
	mk_tex:SetAlpha(0)
	disable_pixel_snap(mk_tex)
	marker:SetSize(1, 1)
	marker:Hide()

	local tick = marker:CreateTexture(nil, "OVERLAY", nil, 3)
	tick:SetColorTexture(1, 1, 1, 1)
	tick:SetWidth(2)
	tick:SetAlpha(0)

	km = {
		clip = clip,
		positioner = positioner,
		marker = marker,
		tick = tick,
		unit = nil,
		not_interruptible = false,
		is_channel = false,
		is_empowered = false,
	}
	kick_markers[bar] = km
	return km
end

local function update_kick_marker(bar, frame, unit, is_channel, is_empowered, not_interruptible, anchor_target)
	if not bar or not is_kick_unit(unit) then
		hide_kick_marker(bar)
		return
	end
	local db = PitBull4_CastBar:GetLayoutDB(frame)
	if not db or not db.show_kick_marker then
		hide_kick_marker(bar)
		return
	end
	if not active_kick_spell or not GetSpellCooldownDuration or not EvaluateColorValueFromBoolean then
		hide_kick_marker(bar)
		return
	end
	-- Kick marker assumes horizontal cast bar geometry
	if bar:GetOrientation() == "VERTICAL" then
		hide_kick_marker(bar)
		return
	end

	local cast_dur, resolved_empowered = get_unit_cast_duration(unit, is_channel, is_empowered, true)
	if not cast_dur or not cast_dur.GetTotalDuration or not cast_dur.GetElapsedDuration then
		return
	end
	local interrupt_cd = GetSpellCooldownDuration(active_kick_spell)
	if not interrupt_cd or not interrupt_cd.GetRemainingDuration then
		return
	end

	local km = ensure_kick_marker(bar)
	local target = anchor_target or bar
	km.clip:ClearAllPoints()
	if not anchor_target and bar.icon then
		-- Anchor to the fill region of BetterStatusBar (excluding its icon)
		local leading = bar.icon_position
		if bar.reverse then
			leading = not leading
		end
		if leading then
			km.clip:SetPoint("TOPLEFT", bar.icon, "TOPRIGHT", 0, 0)
			km.clip:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 0, 0)
		else
			km.clip:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, 0)
			km.clip:SetPoint("BOTTOMRIGHT", bar.icon, "BOTTOMLEFT", 0, 0)
		end
	else
		km.clip:SetAllPoints(target)
	end

	local base_level = target:GetFrameLevel()
	km.clip:SetFrameStrata(target:GetFrameStrata())
	km.clip:SetFrameLevel(base_level + 3)
	km.positioner:SetFrameLevel(base_level + 3)
	km.marker:SetFrameLevel(base_level + 4)

	local bar_w = km.clip:GetWidth()
	local bar_h = km.clip:GetHeight()
	if not IsValueAccessible(bar_w) or not IsValueAccessible(bar_h) then
		return
	end
	if not bar_w or bar_w <= 0 or not bar_h or bar_h <= 0 then
		-- Store state so OnSizeChanged can finish layout once sized
		km.unit = unit
		km.is_channel = is_channel and true or false
		km.is_empowered = resolved_empowered and true or false
		km.not_interruptible = type(not_interruptible) == "nil" and false or not_interruptible
		return
	end

	km.unit = unit
	km.is_channel = is_channel and true or false
	km.is_empowered = resolved_empowered and true or false
	km.not_interruptible = type(not_interruptible) == "nil" and false or not_interruptible

	local total_dur = cast_dur:GetTotalDuration()
	km.positioner:SetSize(bar_w, bar_h)
	km.marker:SetSize(bar_w, bar_h)
	km.positioner:SetMinMaxValues(0, total_dur)
	km.marker:SetMinMaxValues(0, total_dur)
	km.positioner:SetValue(cast_dur:GetElapsedDuration())
	km.marker:SetValue(interrupt_cd:GetRemainingDuration())

	local reverse = bar:GetReverse() and true or false
	local time_runs_left = (km.is_channel and not km.is_empowered) ~= reverse
	local fill_style = Enum and Enum.StatusBarFillStyle
	if time_runs_left then
		if fill_style and km.positioner.SetFillStyle then
			km.positioner:SetFillStyle(fill_style.Reverse)
			km.marker:SetFillStyle(fill_style.Reverse)
		end
		disable_pixel_snap(km.positioner:GetStatusBarTexture())
		disable_pixel_snap(km.marker:GetStatusBarTexture())
		km.marker:ClearAllPoints()
		km.tick:ClearAllPoints()
		km.marker:SetPoint("RIGHT", km.positioner:GetStatusBarTexture(), "LEFT")
		km.tick:SetPoint("TOP", km.marker, "TOP", 0, 0)
		km.tick:SetPoint("BOTTOM", km.marker, "BOTTOM", 0, 0)
		km.tick:SetPoint("RIGHT", km.marker:GetStatusBarTexture(), "LEFT")
	else
		if fill_style and km.positioner.SetFillStyle then
			km.positioner:SetFillStyle(fill_style.Standard)
			km.marker:SetFillStyle(fill_style.Standard)
		end
		disable_pixel_snap(km.positioner:GetStatusBarTexture())
		disable_pixel_snap(km.marker:GetStatusBarTexture())
		km.marker:ClearAllPoints()
		km.tick:ClearAllPoints()
		km.marker:SetPoint("LEFT", km.positioner:GetStatusBarTexture(), "RIGHT")
		km.tick:SetPoint("TOP", km.marker, "TOP", 0, 0)
		km.tick:SetPoint("BOTTOM", km.marker, "BOTTOM", 0, 0)
		km.tick:SetPoint("LEFT", km.marker:GetStatusBarTexture(), "RIGHT")
	end

	km.clip:Show()
	km.positioner:Show()
	km.marker:Show()
	apply_kick_alpha(km, interrupt_cd)

	if not active_kick_bars[bar] then
		active_kick_bars[bar] = true
		active_kick_count = active_kick_count + 1
		if active_kick_count == 1 then
			PitBull4_CastBar:_StartKickWatcher()
		end
	end
end

local kick_watcher = CreateFrame("Frame")
kick_watcher:Hide()

local function kick_watcher_on_event(self)
	self:Show()
end

local function kick_watcher_on_update(self)
	self:Hide()
	for bar in pairs(active_kick_bars) do
		if bar:IsShown() then
			refresh_kick_marker(bar)
		else
			hide_kick_marker(bar)
		end
	end
end

kick_watcher:SetScript("OnEvent", kick_watcher_on_event)
kick_watcher:SetScript("OnUpdate", kick_watcher_on_update)

local function kick_ticker_callback()
	if not active_kick_spell or not GetSpellCooldownDuration then
		for bar in pairs(active_kick_bars) do
			hide_kick_marker(bar)
		end
		return
	end
	local interrupt_cd = GetSpellCooldownDuration(active_kick_spell)
	for bar in pairs(active_kick_bars) do
		local km = kick_markers[bar]
		if not bar:IsShown() or not km or not km.clip:IsShown() then
			hide_kick_marker(bar)
		elseif interrupt_cd then
			apply_kick_alpha(km, interrupt_cd)
		end
	end
end

function PitBull4_CastBar:_StartKickWatcher()
	kick_watcher:RegisterEvent("SPELL_UPDATE_COOLDOWN")
	kick_watcher:RegisterEvent("SPELL_UPDATE_USABLE")
	if C_Timer and C_Timer.NewTicker and not kick_ticker then
		kick_ticker = C_Timer.NewTicker(0.1, kick_ticker_callback)
	end
end

function PitBull4_CastBar:_StopKickWatcher()
	kick_watcher:UnregisterEvent("SPELL_UPDATE_COOLDOWN")
	kick_watcher:UnregisterEvent("SPELL_UPDATE_USABLE")
	kick_watcher:Hide()
	if kick_ticker then
		kick_ticker:Cancel()
		kick_ticker = nil
	end
end

local function secret_status_on_update(self, elapsed)
	local wait = (self._time_wait or 0) - elapsed
	if wait > 0 then
		self._time_wait = wait
		return
	end
	wait = wait + SECRET_TIME_STEP
	if wait <= 0 then
		wait = SECRET_TIME_STEP
	end
	self._time_wait = wait
	local dur = self.GetTimerDuration and self:GetTimerDuration() or nil
	if dur and dur.GetRemainingDuration then
		self._time_fs:SetFormattedText("%.1f", dur:GetRemainingDuration())
	end
end

local function layout_secret_overlay(overlay, bar)
	local show_icon = overlay.show_icon
	local orientation = bar:GetOrientation()
	local reverse = bar:GetReverse() and true or false
	local icon_leading = overlay.icon_on_left
	if reverse then
		icon_leading = not icon_leading
	end

	local w = bar:GetWidth()
	local h = bar:GetHeight()
	local size = 0
	if IsValueAccessible(w) and IsValueAccessible(h) then
		size = orientation == "VERTICAL" and (w or 0) or (h or 0)
	end

	overlay.icon:ClearAllPoints()
	overlay.status:ClearAllPoints()

	if show_icon and size > 0 then
		overlay.icon:SetSize(size, size)
		overlay.icon:Show()
		if orientation == "VERTICAL" then
			if icon_leading then
				overlay.icon:SetPoint("BOTTOMLEFT", overlay.root, "BOTTOMLEFT")
				overlay.icon:SetPoint("BOTTOMRIGHT", overlay.root, "BOTTOMRIGHT")
				overlay.status:SetPoint("BOTTOMLEFT", overlay.icon, "TOPLEFT")
				overlay.status:SetPoint("TOPRIGHT", overlay.root, "TOPRIGHT")
			else
				overlay.icon:SetPoint("TOPLEFT", overlay.root, "TOPLEFT")
				overlay.icon:SetPoint("TOPRIGHT", overlay.root, "TOPRIGHT")
				overlay.status:SetPoint("TOPLEFT", overlay.icon, "BOTTOMLEFT")
				overlay.status:SetPoint("BOTTOMRIGHT", overlay.root, "BOTTOMRIGHT")
			end
		else
			if icon_leading then
				overlay.icon:SetPoint("TOPLEFT", overlay.root, "TOPLEFT")
				overlay.icon:SetPoint("BOTTOMLEFT", overlay.root, "BOTTOMLEFT")
				overlay.status:SetPoint("TOPLEFT", overlay.icon, "TOPRIGHT")
				overlay.status:SetPoint("BOTTOMRIGHT", overlay.root, "BOTTOMRIGHT")
			else
				overlay.icon:SetPoint("TOPRIGHT", overlay.root, "TOPRIGHT")
				overlay.icon:SetPoint("BOTTOMRIGHT", overlay.root, "BOTTOMRIGHT")
				overlay.status:SetPoint("TOPLEFT", overlay.root, "TOPLEFT")
				overlay.status:SetPoint("BOTTOMRIGHT", overlay.icon, "BOTTOMLEFT")
			end
		end
	else
		overlay.icon:Hide()
		overlay.status:SetAllPoints(overlay.root)
	end

	-- Size and position shield icon so it never overlaps spell text or timer
	overlay.shield_icon:ClearAllPoints()
	overlay.time:ClearAllPoints()
	if show_icon and size > 0 then
		local badge_size = math.floor(size * 0.65)
		if badge_size < 10 then
			badge_size = 10
		elseif badge_size > 16 then
			badge_size = 16
		end
		overlay.shield_icon:SetSize(badge_size, badge_size)
		overlay.shield_icon:SetPoint("BOTTOMRIGHT", overlay.icon, "BOTTOMRIGHT", 1, -1)
		overlay.time:SetPoint("RIGHT", overlay.text_frame, "RIGHT", -3, 0)
	else
		local shield_size = size > 0 and (size - 2) or 12
		if shield_size < 10 then
			shield_size = 10
		elseif shield_size > 16 then
			shield_size = 16
		end
		overlay.shield_icon:SetSize(shield_size, shield_size)
		overlay.shield_icon:SetPoint("RIGHT", overlay.status, "RIGHT", -2, 0)
		overlay.time:SetPoint("RIGHT", overlay.text_frame, "RIGHT", -(shield_size + 5), 0)
	end
end

local function secret_overlay_on_size_changed(self)
	local overlay = self._overlay
	local bar = self._bar
	if not overlay or not bar then
		return
	end
	layout_secret_overlay(overlay, bar)
	local km = kick_markers[bar]
	if km and km.unit and overlay.frame then
		update_kick_marker(bar, overlay.frame, km.unit, km.is_channel, km.is_empowered, km.not_interruptible, overlay.status)
	end
end

local function ensure_secret_overlay(bar)
	local overlay = secret_overlays[bar]
	if overlay then
		return overlay
	end

	local root = CreateFrame("Frame", nil, bar)
	root:SetAllPoints(bar)
	root:EnableMouse(false)
	root:Hide()

	local icon = root:CreateTexture(nil, "ARTWORK")
	icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	icon:Hide()

	local status = CreateFrame("StatusBar", nil, root)
	status:SetAllPoints(root)
	status:EnableMouse(false)
	status:SetStatusBarTexture([[Interface\TargetingFrame\UI-StatusBar]])
	status:SetMinMaxValues(0, 1)
	status:SetValue(0)

	-- Uninterruptible shield indicator hosted on a child Frame (SetAlphaFromBoolean
	-- is reliable on Frames on Midnight / WoW Forever).
	local shield_host = CreateFrame("Frame", nil, root)
	shield_host:SetAllPoints(root)
	shield_host:EnableMouse(false)
	shield_host:SetAlpha(0)

	local shield_icon = shield_host:CreateTexture(nil, "OVERLAY")
	shield_icon:SetPoint("RIGHT", shield_host, "RIGHT", -2, 0)
	shield_icon:SetSize(14, 14)
	if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("UI-CastingBar-Shield") then
		shield_icon:SetAtlas("UI-CastingBar-Shield", false)
	else
		shield_icon:SetTexture([[Interface\CastingBar\UI-CastingBar-Small-Shield]])
	end

	local text_frame = CreateFrame("Frame", nil, status)
	text_frame:SetAllPoints(status)
	text_frame:EnableMouse(false)

	local time_fs = text_frame:CreateFontString(nil, "OVERLAY")
	time_fs:SetJustifyH("RIGHT")
	time_fs:SetWordWrap(false)
	time_fs:SetMaxLines(1)
	time_fs:SetPoint("RIGHT", text_frame, "RIGHT", -3, 0)
	time_fs:SetTextColor(1, 1, 1, 1)

	local text_fs = text_frame:CreateFontString(nil, "OVERLAY")
	text_fs:SetJustifyH("LEFT")
	text_fs:SetWordWrap(false)
	text_fs:SetMaxLines(1)
	text_fs:SetPoint("LEFT", text_frame, "LEFT", 3, 0)
	text_fs:SetPoint("RIGHT", time_fs, "LEFT", -4, 0)
	text_fs:SetTextColor(1, 1, 1, 1)

	status._time_fs = time_fs

	overlay = {
		root = root,
		icon = icon,
		status = status,
		shield_host = shield_host,
		shield_icon = shield_icon,
		text_frame = text_frame,
		text = text_fs,
		time = time_fs,
		show_icon = true,
		icon_on_left = true,
		font_path = nil,
		font_size = nil,
		frame = nil,
	}
	root._overlay = overlay
	root._bar = bar
	root:SetScript("OnSizeChanged", secret_overlay_on_size_changed)

	secret_overlays[bar] = overlay
	return overlay
end

local function hide_secret_overlay(bar)
	local overlay = secret_overlays[bar]
	if not overlay then
		return
	end
	overlay.status:SetScript("OnUpdate", nil)
	overlay.root:Hide()
	overlay.shield_host:SetAlpha(0)
	overlay.text:SetText("")
	overlay.time:SetText("")
	overlay.frame = nil
end

local function apply_secret_overlay(self, bar, frame, data)
	local db = self:GetLayoutDB(frame)
	local overlay = ensure_secret_overlay(bar)
	overlay.frame = frame
	overlay.show_icon = db.show_icon and true or false
	overlay.icon_on_left = db.icon_on_left and true or false

	local bar_strata = bar:GetFrameStrata()
	local bar_level = bar:GetFrameLevel()
	overlay.root:SetFrameStrata(bar_strata)
	overlay.root:SetFrameLevel(bar_level + 1)
	overlay.status:SetFrameStrata(bar_strata)
	overlay.status:SetFrameLevel(bar_level + 1)
	overlay.shield_host:SetFrameStrata(bar_strata)
	overlay.shield_host:SetFrameLevel(bar_level + 2)
	overlay.text_frame:SetFrameStrata(bar_strata)
	overlay.text_frame:SetFrameLevel(bar_level + 6)

	local texture = self:GetTexture(frame)
	overlay.status:SetStatusBarTexture(texture)
	overlay.status:SetOrientation(bar:GetOrientation())
	if overlay.status.SetReverseFill then
		overlay.status:SetReverseFill(bar:GetReverse() and true or false)
	end

	layout_secret_overlay(overlay, bar)

	-- Match PitBull4 frame font without redundant SetFont calls
	local font_path, font_size = frame:GetFont(nil, 1)
	if font_path and (overlay.font_path ~= font_path or overlay.font_size ~= font_size) then
		overlay.font_path = font_path
		overlay.font_size = font_size
		overlay.text:SetFont(font_path, font_size, "")
		overlay.text:SetShadowColor(0, 0, 0, 1)
		overlay.text:SetShadowOffset(0.8, -0.8)
		overlay.time:SetFont(font_path, font_size, "")
		overlay.time:SetShadowColor(0, 0, 0, 1)
		overlay.time:SetShadowOffset(0.8, -0.8)
	end

	-- Pass raw icon directly to SetTexture (never inspect/compare secret icon)
	if overlay.show_icon then
		if type(data.raw_icon) ~= "nil" then
			overlay.icon:SetTexture(data.raw_icon)
		else
			overlay.icon:SetTexture(FALLBACK_ICON)
		end
	end

	-- Pass raw spell name directly to SetText (never inspect/concatenate secret string)
	if type(data.raw_name) ~= "nil" then
		overlay.text:SetText(data.raw_name)
	else
		overlay.text:SetText("")
	end

	-- Color bar for notInterruptible using C_CurveUtil.EvaluateColorValueFromBoolean
	local not_int = data.not_interruptible
	if type(not_int) == "nil" then
		not_int = false
	end
	local global_db = self.db.profile.global
	local int_color = db.custom_color
		or (data.channeling and global_db.channel_interruptible_color or global_db.casting_interruptible_color)
	local unint_color = data.channeling and global_db.channel_uninterruptible_color or global_db.casting_uninterruptible_color
	local r, g, b
	if EvaluateColorValueFromBoolean then
		r = EvaluateColorValueFromBoolean(not_int, unint_color[1], int_color[1])
		g = EvaluateColorValueFromBoolean(not_int, unint_color[2], int_color[2])
		b = EvaluateColorValueFromBoolean(not_int, unint_color[3], int_color[3])
	else
		local c = SafeBoolean(not_int, false) and unint_color or int_color
		r, g, b = c[1], c[2], c[3]
	end
	overlay.status:SetStatusBarColor(r, g, b, db.alpha or 1)

	-- Uninterruptible shield via SetAlphaFromBoolean on child Frame
	if overlay.shield_host.SetAlphaFromBoolean then
		overlay.shield_host:SetAlphaFromBoolean(not_int, 1, 0)
	else
		overlay.shield_host:SetAlpha(SafeBoolean(not_int, false) and 1 or 0)
	end

	-- Drive bar fill natively in C++ via SetTimerDuration
	if data.duration_obj and overlay.status.SetTimerDuration then
		local interp = Enum and Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.Immediate or 0
		local dir
		if data.channeling and not data.empowering then
			dir = Enum and Enum.StatusBarTimerDirection and Enum.StatusBarTimerDirection.RemainingTime or 1
		else
			dir = Enum and Enum.StatusBarTimerDirection and Enum.StatusBarTimerDirection.ElapsedTime or 0
		end
		overlay.status:SetTimerDuration(data.duration_obj, interp, dir)
		overlay.status._time_wait = 0
		overlay.status:SetScript("OnUpdate", secret_status_on_update)
	else
		overlay.status:SetMinMaxValues(0, 1)
		overlay.status:SetValue(1)
		overlay.status:SetScript("OnUpdate", nil)
		overlay.time:SetText("")
	end

	overlay.root:Show()
	return overlay.status
end

--------------------------------------------------------------------------------
-- Timer & lifecycle
--------------------------------------------------------------------------------

local timer_frame = CreateFrame("Frame")
timer_frame:Hide()
timer_frame:SetScript("OnUpdate", function() PitBull4_CastBar:FixCastDataAndUpdateAll() end)

local player_guid
function PitBull4_CastBar:OnEnable()
	player_guid = SafeGUID(UnitGUID("player"))
	refresh_kick_ability()

	timer_frame:Show()

	self:RegisterEvent("UNIT_SPELLCAST_START", "UpdateInfo")
	self:RegisterEvent("UNIT_SPELLCAST_CHANNEL_START", "UpdateInfo")
	self:RegisterEvent("UNIT_SPELLCAST_STOP", "UpdateInfo")
	self:RegisterEvent("UNIT_SPELLCAST_FAILED", "UpdateInfo")
	self:RegisterEvent("UNIT_SPELLCAST_INTERRUPTED", "UpdateInfo")
	self:RegisterEvent("UNIT_SPELLCAST_DELAYED", "UpdateInfo")
	self:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED", "UpdateInfo")
	self:RegisterEvent("UNIT_SPELLCAST_INTERRUPTIBLE", "UpdateInfo")
	self:RegisterEvent("UNIT_SPELLCAST_NOT_INTERRUPTIBLE", "UpdateInfo")
	self:RegisterEvent("UNIT_SPELLCAST_CHANNEL_UPDATE", "UpdateInfo")
	self:RegisterEvent("UNIT_SPELLCAST_CHANNEL_STOP", "UpdateInfo")
	Compat.RegisterOptionalEvent(self, "UNIT_SPELLCAST_EMPOWER_START", "UpdateInfo")
	Compat.RegisterOptionalEvent(self, "UNIT_SPELLCAST_EMPOWER_UPDATE", "UpdateInfo")
	Compat.RegisterOptionalEvent(self, "UNIT_SPELLCAST_EMPOWER_STOP", "UpdateInfo")
	self:RegisterEvent("INSTANCE_ENCOUNTER_ENGAGE_UNIT")
	self:RegisterEvent("PLAYER_TARGET_CHANGED")
	self:RegisterEvent("PLAYER_FOCUS_CHANGED")
	self:RegisterEvent("SPELLS_CHANGED", "OnKickAbilityChanged")
	self:RegisterEvent("UNIT_PET", "OnUnitPet")
	self:RegisterEvent("PLAYER_ENTERING_WORLD", "OnKickAbilityChanged")
	if Compat.IsForever or Compat.IsEra then
		local player_class = get_player_class()
		if player_class == "WARRIOR" or player_class == "DRUID" then
			self:RegisterEvent("UPDATE_SHAPESHIFT_FORM", "OnKickAbilityChanged")
		end
	end
end

function PitBull4_CastBar:OnDisable()
	timer_frame:Hide()
	self:_StopKickWatcher()
	for bar in pairs(active_kick_bars) do
		hide_kick_marker(bar)
	end
	wipe(active_kick_bars)
	active_kick_count = 0
end

function PitBull4_CastBar:OnKickAbilityChanged()
	refresh_kick_ability()
	self:UpdateForUnitID("target")
	self:UpdateForUnitID("focus")
end

function PitBull4_CastBar:OnUnitPet(event, unit)
	if unit == "player" then
		self:OnKickAbilityChanged()
	end
end

function PitBull4_CastBar:PLAYER_TARGET_CHANGED()
	self:UpdateInfo("PLAYER_TARGET_CHANGED", "target")
end

function PitBull4_CastBar:PLAYER_FOCUS_CHANGED()
	self:UpdateInfo("PLAYER_FOCUS_CHANGED", "focus")
end

function PitBull4_CastBar:FixCastDataAndUpdateAll()
	self:FixCastData()
	self:UpdateAll()
end

local new, del
do
	local pool = setmetatable({}, {__mode='k'})
	function new()
		local t = next(pool)
		if t then
			pool[t] = nil
			return t
		end

		return {}
	end
	function del(t)
		wipe(t)
		pool[t] = true
	end
end

local function has_non_secret_cast()
	for _, data in pairs(cast_data) do
		if not data.secret then
			return true
		end
	end
	return false
end

local function clear_cast_data(key)
	local data = cast_data[key]
	if data then
		cast_data[key] = del(data)
	end
	if not has_non_secret_cast() then
		timer_frame:Hide()
	end
end

function PitBull4_CastBar:UpdateFrame(frame)
	local result = BaseUpdateFrame(self, frame)
	local bar = frame.CastBar
	if not bar then
		return result
	end

	if PitBull4:IsInConfigMode() or frame.force_show then
		hide_secret_overlay(bar)
		hide_kick_marker(bar)
		return result
	end

	local key = GetCastKeyForFrame(frame)
	local data = key and cast_data[key] or nil
	if data and data.secret then
		local status_bar = apply_secret_overlay(self, bar, frame, data)
		update_kick_marker(bar, frame, key, data.channeling, data.empowering, data.not_interruptible, status_bar)
	else
		hide_secret_overlay(bar)
		if data and (data.casting or data.channeling) and not data.fade_out then
			update_kick_marker(bar, frame, key, data.channeling, data.empowering, not data.interruptible, nil)
		else
			hide_kick_marker(bar)
		end
	end

	return result
end

function PitBull4_CastBar:ClearFrame(frame)
	local bar = frame.CastBar
	if bar then
		hide_secret_overlay(bar)
		hide_kick_marker(bar)
	end
	return BaseClearFrame(self, frame)
end

function PitBull4_CastBar:OnHide(frame)
	local bar = frame.CastBar
	if bar then
		hide_secret_overlay(bar)
		hide_kick_marker(bar)
	end
	return BaseOnHide(self, frame)
end

function PitBull4_CastBar:GetValue(frame)
	local key = GetCastKeyForFrame(frame)
	local data = key and cast_data[key] or nil
	if frame.is_wacky or not data then
		self:UpdateInfo(nil, key or frame.unit)
		data = key and cast_data[key] or nil
	end

	local db = self:GetLayoutDB(frame)
	if not data then
		if db.auto_hide then
			return nil
		end
		return 0, nil, nil
	end

	if data.secret then
		-- Native StatusBar overlay renders progress, icon, name, and timer.
		return 0, nil, nil
	end

	local icon = db.show_icon and data.icon or nil

	if data.casting then
		local start_time = data.start_time
		return (GetTime() - start_time) / (data.end_time - start_time), nil, icon
	elseif data.channeling then
		local end_time = data.end_time
		return (end_time - GetTime()) / (end_time - data.start_time), nil, icon
	elseif data.fade_out then
		return frame.CastBar and frame.CastBar:GetValue() or 0, nil, icon
	end

	if db.auto_hide then
		return nil
	end
	return 0, nil, icon
end

function PitBull4_CastBar:GetExampleValue(frame)
	local db = self:GetLayoutDB(frame)
	return EXAMPLE_VALUE, nil, db.show_icon and EXAMPLE_ICON or nil
end

function PitBull4_CastBar:GetColor(frame, value)
	local key = GetCastKeyForFrame(frame)
	local data = key and cast_data[key] or nil
	if not data or data.secret then
		return 0, 0, 0, 0
	end

	if data.casting then
		if data.interruptible then
			local r, g, b = unpack(self.db.profile.global.casting_interruptible_color)
			return r, g, b, 1
		else
			local r, g, b = unpack(self.db.profile.global.casting_uninterruptible_color)
			return r, g, b, 1
		end
	elseif data.channeling then
		if data.interruptible then
			local r, g, b = unpack(self.db.profile.global.channel_interruptible_color)
			return r, g, b, 1
		else
			local r, g, b = unpack(self.db.profile.global.channel_uninterruptible_color)
			return r, g, b, 1
		end
	elseif data.fade_out then
		local alpha, r, g, b
		local stop_time = data.stop_time
		if stop_time then
			alpha = stop_time - GetTime() + 1
		else
			alpha = 0
		end
		if alpha >= 1 then
			alpha = 1
		end
		if alpha <= 0 then
			return 0, 0, 0, 0
		else
			-- Decide which color to use
			if not data.was_channeling then -- Last cast was a normal one...
				if data.failed then
					r, g, b = unpack(self.db.profile.global.casting_failed_color)
				else
					r, g, b = unpack(self.db.profile.global.casting_complete_color)
				end
			else
				if data.interruptible then -- Last cast was a channel...
					r, g, b = unpack(self.db.profile.global.channel_interruptible_color)
				else
					r, g, b = unpack(self.db.profile.global.channel_uninterruptible_color)
				end
			end
			return r, g, b, alpha
		end
	end
	return 0, 0, 0, 0
end

function PitBull4_CastBar:GetBackgroundColor(frame, value)
	local key = GetCastKeyForFrame(frame)
	local data = key and cast_data[key] or nil

	if not data then
		if not self:GetLayoutDB(frame).idle_background then
			return nil, nil, nil, 0
		end
	elseif data.fade_out then
		local alpha
		local stop_time = data.stop_time
		if stop_time then
			alpha = stop_time - GetTime() + 1
		else
			alpha = 0
		end
		if alpha >= 1 then
			alpha = 1
		end
		if alpha <= 0 then
			alpha = 0
		end
		return nil, nil, nil, alpha
	end
end

function PitBull4_CastBar:GetExampleColor(frame, value)
	return 0, 1, 0, 1
end

function PitBull4_CastBar:ClearFramesByGUID(guid)
	for frame in PitBull4:IterateFramesForGUID(guid) do
		self:Update(frame)
	end
end

function PitBull4_CastBar:UpdateInfo(event, unit, event_cast_id)
	local key = SafeUnitToken(unit)
	if not key then
		return
	end

	local raw_name, _, raw_icon, start_time, end_time, _, cast_id, uninterruptible = UnitCastingInfo(unit)
	local channeling = false
	local empowering = false
	if type(raw_name) == "nil" then
		local is_empowered
		raw_name, _, raw_icon, start_time, end_time, _, uninterruptible, _, is_empowered = UnitChannelInfo(unit)
		if type(raw_name) ~= "nil" then
			channeling = true
			empowering = SafeBoolean(is_empowered, false)
		end
	end

	if type(raw_name) ~= "nil" then
		local is_secret = unit_casting_is_secret(unit)
			or not IsValueAccessible(raw_name)
			or not IsValueAccessible(start_time)
			or not IsValueAccessible(end_time)
			or not IsValueAccessible(uninterruptible)

		if is_secret then
			local dur_obj, resolved_empowered = get_unit_cast_duration(unit, channeling, empowering, false)
			if not dur_obj then
				clear_cast_data(key)
				if event ~= nil then
					self:UpdateForUnitID(key)
				end
				return
			end

			local data = cast_data[key]
			if not data then
				data = new()
				cast_data[key] = data
			else
				wipe(data)
			end

			data.secret = true
			data.casting = not channeling
			data.channeling = channeling
			data.empowering = resolved_empowered
			data.raw_name = raw_name
			data.raw_icon = raw_icon
			data.not_interruptible = type(uninterruptible) == "nil" and false or uninterruptible
			data.duration_obj = dur_obj
			data.fade_out = false
			data.stop_time = nil

			if not has_non_secret_cast() then
				timer_frame:Hide()
			end
			if event ~= nil then
				self:UpdateForUnitID(key)
			end
			return
		end

		local spell = SafeString(raw_name)
		local start_time_seconds = safe_cast_time_seconds(start_time)
		local end_time_seconds = safe_cast_time_seconds(end_time)
		if not spell or not start_time_seconds or not end_time_seconds or end_time_seconds <= start_time_seconds then
			clear_cast_data(key)
			if event ~= nil then
				self:UpdateForUnitID(key)
			end
			return
		end

		local data = cast_data[key]
		if not data then
			data = new()
			cast_data[key] = data
		elseif data.secret then
			wipe(data)
		end

		local icon = SafeValue(raw_icon)
		if safe_compare_temp_icon(icon, TEMP_ICON) then
			icon = nil
		end
		data.secret = false
		data.spell = spell
		data.icon = icon
		data.start_time = start_time_seconds
		data.end_time = end_time_seconds
		data.casting = not channeling
		data.channeling = channeling
		data.empowering = empowering
		data.interruptible = safe_interruptible(uninterruptible)
		data.fade_out = false
		data.was_channeling = channeling -- persistent state even after interrupted
		data.stop_time = nil
		if event ~= "UNIT_SPELLCAST_INTERRUPTED" then
			-- We can't update the cache of the cast_id on UNIT_SPELLCAST_INTERRUPTED because
			-- for whatever reason it ends up giving us 0 inside this event.
			data.cast_id = SafeString(cast_id)
		end
		timer_frame:Show()
		if event ~= nil then
			self:UpdateForUnitID(key)
		end
		return
	end

	local data = cast_data[key]
	if not data then
		if event == "PLAYER_TARGET_CHANGED" or event == "PLAYER_FOCUS_CHANGED" then
			self:UpdateForUnitID(key)
		end
		return
	end

	if data.secret or event == "PLAYER_TARGET_CHANGED" or event == "PLAYER_FOCUS_CHANGED" then
		clear_cast_data(key)
		if event ~= nil then
			self:UpdateForUnitID(key)
		end
		return
	end

	if not data.spell then
		clear_cast_data(key)
		return
	end

	if safe_cast_id_equal(data.cast_id, SafeString(event_cast_id)) then
		-- The event was for the cast we're currently casting
		if event == "UNIT_SPELLCAST_FAILED" or event == "UNIT_SPELLCAST_INTERRUPTED" then
			data.failed = true
		elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
			-- This is necessary because if the interrupt happens just as the cast finishes
			-- it can look to the client like it failed but the server sends the success
			-- message after.
			data.failed = false
		end
	end

	data.casting = false
	data.channeling = false
	data.fade_out = true
	if not data.stop_time then
		data.stop_time = GetTime()
	end
end

local tmp = {}
function PitBull4_CastBar:FixCastData()
	local current_time = GetTime()
	for key, data in pairs(cast_data) do
		tmp[key] = data
	end
	for key, data in pairs(tmp) do
		local found = false
		for frame in PitBull4:IterateFramesForUnitID(key, true) do
			if self:GetLayoutDB(frame).enabled then
				found = true
				if data.secret then
					local name = UnitCastingInfo(key)
					if type(name) == "nil" then
						name = UnitChannelInfo(key)
					end
					if type(name) == "nil" then
						cast_data[key] = del(data)
						self:UpdateForUnitID(key)
					end
				elseif data.casting then
					if current_time > data.end_time and key ~= "player" then
						data.casting = false
						data.fade_out = true
						data.stop_time = current_time
					end
				elseif data.channeling then
					if current_time > data.end_time then
						data.channeling = false
						data.fade_out = true
						data.stop_time = current_time
					end
				elseif data.fade_out then
					local alpha = 0
					local stop_time = data.stop_time
					if stop_time then
						alpha = stop_time - current_time + 1
					end

					if alpha <= 0 then
						cast_data[key] = del(data)
						self:UpdateAll()
					end
				else
					cast_data[key] = del(data)
					self:UpdateAll()
				end
				break
			end
		end
		if not found then
			cast_data[key] = del(data)
		end
	end
	if not has_non_secret_cast() then
		timer_frame:Hide()
	end
	wipe(tmp)
end

function PitBull4_CastBar:INSTANCE_ENCOUNTER_ENGAGE_UNIT()
	for i=1, _G.MAX_BOSS_FRAMES do
		local unit = ("boss%d"):format(i)
		self:UpdateInfo("INSTANCE_ENCOUNTER_ENGAGE_UNIT", unit)
	end
end

PitBull4_CastBar:SetLayoutOptionsFunction(function(self)
	return 'auto_hide', {
		name = L["Auto-hide"],
		desc = L["Automatically hide the cast bar when not casting."],
		type = 'toggle',
		get = function(info)
			return PitBull4.Options.GetLayoutDB(self).auto_hide
		end,
		set = function(info, value)
			PitBull4.Options.GetLayoutDB(self).auto_hide = value

			PitBull4.Options.UpdateFrames()
		end,
	}, 'show_icon', {
		name = L["Show icon"],
		desc = L["Whether to show the icon that is being cast."],
		type = 'toggle',
		get = function(info)
			return PitBull4.Options.GetLayoutDB(self).show_icon
		end,
		set = function(info, value)
			PitBull4.Options.GetLayoutDB(self).show_icon = value

			PitBull4.Options.RefreshFrameLayouts()
		end,
	}, 'icon_on_left', {
		name = L["Icon position"],
		desc = L["What side of the bar to show the icon on."],
		type = 'select',
		values = function(info)
			local db = PitBull4.Options.GetLayoutDB(self)
			local icon_on_left = db.icon_on_left
			local side = db.side
			local reverse = db.reverse

			if not reverse then
				if side == "center" then
					return {
						left = L["Left"],
						right = L["Right"],
					}
				else
					return {
						left = L["Bottom"],
						right = L["Top"],
					}
				end
			else
				if side == "center" then
					return {
						left = L["Right"],
						right = L["Left"],
					}
				else
					return {
						left = L["Top"],
						right = L["Bottom"],
					}
				end
			end
		end,
		get = function(info)
			return PitBull4.Options.GetLayoutDB(self).icon_on_left and "left" or "right"
		end,
		set = function(info, value)
			PitBull4.Options.GetLayoutDB(self).icon_on_left = (value == "left")

			PitBull4.Options.RefreshFrameLayouts()
		end,
		hidden = function(info)
			return not PitBull4.Options.GetLayoutDB(self).show_icon
		end
	}, 'idle_background', {
		name = L["Idle background"],
		desc = L["Show background on the cast bar when nothing is being cast."],
		type = 'toggle',
		get = function(info)
			local db = PitBull4.Options.GetLayoutDB(self)
			return db.idle_background and not db.auto_hide
		end,
		set = function(info, value)
			PitBull4.Options.GetLayoutDB(self).idle_background = value

			PitBull4.Options.RefreshFrameLayouts()
		end,
		disabled = function(info)
			return PitBull4.Options.GetLayoutDB(self).auto_hide
		end,
	}, 'show_kick_marker', {
		name = L["Kick-readiness marker"],
		desc = L["Show a marker on target and focus cast bars indicating when your interrupt will be ready."],
		type = 'toggle',
		get = function(info)
			return PitBull4.Options.GetLayoutDB(self).show_kick_marker
		end,
		set = function(info, value)
			PitBull4.Options.GetLayoutDB(self).show_kick_marker = value

			PitBull4.Options.UpdateFrames()
		end,
	}
end)

PitBull4_CastBar:SetColorOptionsFunction(function(self)
	return 'casting', {
		type = 'group',
		name = L["Casting"],
		inline = true,
		args = {
			casting_interruptible_color = {
				type = 'color',
				name = L["Interruptible"],
				desc = L["Sets which color to use on casting bar of casts that are interruptible."],
				get = function(info)
					return unpack(self.db.profile.global.casting_interruptible_color)
				end,
				set = function(info, r, g, b)
					self.db.profile.global.casting_interruptible_color = { r, g, b }
					self:UpdateAll()
				end,
				order = 1,
			},
			casting_uninterruptible_color = {
				type = 'color',
				name = L["Uninterruptible"],
				desc = L["Sets which color to use on casting bar of casts that are not interruptible."],
				get = function(info)
					return unpack(self.db.profile.global.casting_uninterruptible_color)
				end,
				set = function(info, r, g, b)
					self.db.profile.global.casting_uninterruptible_color = { r, g, b }
					self:UpdateAll()
				end,
				order = 2,
			},
			casting_complete_color = {
				type = 'color',
				name = L["Complete"],
				desc = L["Sets which color to use on casting bar of casts that completed."],
				get = function(info)
					return unpack(self.db.profile.global.casting_complete_color)
				end,
				set = function(info, r, g, b)
					self.db.profile.global.casting_complete_color = { r, g, b }
					self:UpdateAll()
				end,
				order = 3,
			},
			casting_failed_color = {
				type = 'color',
				name = L["Failed"],
				desc = L["Sets which color to use on casting bar of casts that failed."],
				get = function(info)
					return unpack(self.db.profile.global.casting_failed_color)
				end,
				set = function(info, r, g, b)
					self.db.profile.global.casting_failed_color = { r, g, b }
					self:UpdateAll()
				end,
				order = 4,
			},
		},
	}, 'channeling', {
		type = 'group',
		name = L["Channeling"],
		inline = true,
		args = {
			channel_interruptible_color = {
				type = 'color',
				name = L["Interruptible"],
				desc = L["Sets which color to use on casting bar of channeled casts that are interruptible."],
				get = function(info)
					return unpack(self.db.profile.global.channel_interruptible_color)
				end,
				set = function(info, r, g, b)
					self.db.profile.global.channel_interruptible_color = { r, g, b }
					self:UpdateAll()
				end,
				order = 1,
			},
			channel_uninterruptible_color = {
				type = 'color',
				name = L["Uninterruptible"],
				desc = L["Sets which color to use on casting bar of channeled casts that are not interruptible."],
				get = function(info)
					return unpack(self.db.profile.global.channel_uninterruptible_color)
				end,
				set = function(info, r, g, b)
					self.db.profile.global.channel_uninterruptible_color = { r, g, b }
					self:UpdateAll()
				end,
				order = 2,
			},
		},
	},
	function(info)
		self.db.profile.global.casting_interruptible_color = { 1, 0.7, 0 }
		self.db.profile.global.casting_uninterruptible_color = { 1, 222/255, 144/255 }
		self.db.profile.global.casting_complete_color = { 0, 1, 0 }
		self.db.profile.global.casting_failed_color = { 1, 0, 0 }
		self.db.profile.global.channel_interruptible_color = { 0, 0, 1 }
		self.db.profile.global.channel_uninterruptible_color = { 96/255, 180/255, 211/255 }
	end
end)
