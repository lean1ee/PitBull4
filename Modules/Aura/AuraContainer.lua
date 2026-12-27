-- AuraContainer.lua : Native 12.1 / WoW Forever Blizzard_AuraContainer backend.

local PitBull4 = _G.PitBull4
local PitBull4_Aura = PitBull4:GetModule("Aura")

local Compat = PitBull4.Compat
local Utils = PitBull4.Utils
local IsValueAccessible = Compat.IsValueAccessible
local IsTableAccessible = Compat.IsTableAccessible
local SafeBoolean = Utils.SafeBoolean
local SafeNumber = Utils.SafeNumber
local SafeString = Utils.SafeString

local CreateFrame = _G.CreateFrame
local CreateColor = _G.CreateColor
local C_UnitAuras = _G.C_UnitAuras
local C_Secrets = _G.C_Secrets
local C_CurveUtil = _G.C_CurveUtil
local C_StringUtil = _G.C_StringUtil
local C_DurationUtil = _G.C_DurationUtil
local Enum = _G.Enum
local UnitIsFriend = _G.UnitIsFriend
local UIParent = _G.UIParent
local pcall = _G.pcall
local pairs = _G.pairs
local type = _G.type
local math_floor = math.floor
local string_format = string.format
local wipe = _G.table.wipe

local ShouldAurasBeSecret = C_Secrets and C_Secrets.ShouldAurasBeSecret
local GetAuraDataByAuraInstanceID = C_UnitAuras and C_UnitAuras.GetAuraDataByAuraInstanceID

local BORDER_PATH = [[Interface\AddOns\PitBull4\Modules\Aura\border]]

-- Weak-keyed state tables: never write fields onto Blizzard-owned AuraContainer
-- buttons or containers to avoid taint or restricted-access faults.
local button_data = setmetatable({}, { __mode = "k" })
local container_data = setmetatable({}, { __mode = "k" })
local active_containers = setmetatable({}, { __mode = "k" })
local pending_restyle_containers = setmetatable({}, { __mode = "k" })

-- Stale-aura ghost tracker for WoW Forever (PR #3710) on "player".
local player_auras_by_name = {}

-- Cached feature probe result.
local aura_container_supported = nil

-- Shared duration formatter and color curve (built lazily once).
local shared_duration_formatter
local shared_duration_formatter_built = false
local shared_time_color_curve
local shared_time_color_prop

-- Cached dispel color map and fingerprint.
local cached_dispel_color_map
local cached_dispel_color_fp

-- Mirroring lookup tables (same semantics as Layout.lua).
local horizontal_mirrored_growth = setmetatable({}, {
	__index = function(self, key)
		local value = key:gsub("left", "temp"):gsub("right", "left"):gsub("temp", "right")
		self[key] = value
		return value
	end,
})

local vertical_mirrored_growth = setmetatable({}, {
	__index = function(self, key)
		local value = key:gsub("down", "temp"):gsub("up", "down"):gsub("temp", "up")
		self[key] = value
		return value
	end,
})

local horizontal_mirrored_point = setmetatable({}, {
	__index = function(self, key)
		local value = key:gsub("LEFT", "temp"):gsub("RIGHT", "LEFT"):gsub("temp", "RIGHT")
		self[key] = value
		return value
	end,
})

local vertical_mirrored_point = setmetatable({}, {
	__index = function(self, key)
		local value = key:gsub("BOTTOM", "temp"):gsub("TOP", "BOTTOM"):gsub("temp", "TOP")
		self[key] = value
		return value
	end,
})

local GET_CONTROL_POINT = {
	TOPLEFT_TOP        = "BOTTOMLEFT",
	TOPRIGHT_TOP       = "BOTTOMRIGHT",
	TOPLEFT_LEFT       = "TOPRIGHT",
	TOPRIGHT_RIGHT     = "TOPLEFT",
	BOTTOMLEFT_BOTTOM  = "TOPLEFT",
	BOTTOMRIGHT_BOTTOM = "TOPRIGHT",
	BOTTOMLEFT_LEFT    = "BOTTOMRIGHT",
	BOTTOMRIGHT_RIGHT  = "BOTTOMLEFT",
}

-- growth -> { vertical, h_name, v_name, flow_anchor }
local GROWTH_MAP = {
	right_down = { false, "Right", "Down", "TOPLEFT" },
	right_up   = { false, "Right", "Up",   "BOTTOMLEFT" },
	left_down  = { false, "Left",  "Down", "TOPRIGHT" },
	left_up    = { false, "Left",  "Up",   "BOTTOMRIGHT" },
	down_right = { true,  "Right", "Down", "TOPLEFT" },
	down_left  = { true,  "Left",  "Down", "TOPRIGHT" },
	up_right   = { true,  "Right", "Up",   "BOTTOMLEFT" },
	up_left    = { true,  "Left",  "Up",   "BOTTOMRIGHT" },
}

local ENCHANT_SLOT_NAMES = { "MainHand", "OffHand", "Ranged" }

local DISPEL_KEYS = { "Magic", "Curse", "Disease", "Poison", "Enrage" }

local function are_auras_secret()
	if not ShouldAurasBeSecret then
		return false
	end
	local ok, secret = pcall(ShouldAurasBeSecret)
	return ok and SafeBoolean(secret, false) or false
end
PitBull4_Aura.AreAurasSecret = are_auras_secret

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

local function get_duration_formatter()
	if shared_duration_formatter_built then
		return shared_duration_formatter
	end
	shared_duration_formatter_built = true

	if C_StringUtil and C_StringUtil.CreateNumericRuleFormatter then
		local r = Enum and Enum.NumericRuleFormatRounding
		local up = (r and r.Up) or 1
		local ok, fmt = pcall(C_StringUtil.CreateNumericRuleFormatter)
		if ok and fmt and fmt.SetBreakpoints then
			local ok_bp = pcall(fmt.SetBreakpoints, fmt, {
				{ threshold = 0,      format = "%d",  step = 1,     rounding = up },
				{ threshold = 90,     format = "%dm", step = 60,    rounding = up, components = { { div = 60 } } },
				{ threshold = 5401,   format = "%dh", step = 3600,  rounding = up, components = { { div = 3600 } } },
				{ threshold = 129601, format = "%dd", step = 86400, rounding = up, components = { { div = 86400 } } },
			})
			if ok_bp then
				shared_duration_formatter = fmt
				return shared_duration_formatter
			end
		end
	end

	if C_StringUtil and C_StringUtil.CreateSecondsFormatter then
		local ok, fmt = pcall(C_StringUtil.CreateSecondsFormatter)
		if ok and fmt then
			shared_duration_formatter = fmt
		end
	end

	return shared_duration_formatter
end

local function get_time_color_curve()
	if shared_time_color_curve ~= nil then
		return shared_time_color_curve, shared_time_color_prop
	end
	if not C_CurveUtil or not C_CurveUtil.CreateColorCurve or not CreateColor then
		shared_time_color_curve = false
		return nil, nil
	end

	local curve = C_CurveUtil.CreateColorCurve()
	local props = Enum and Enum.DurationTextBindingProperty
	local prop = props and props.RemainingDurationPercent
	if prop ~= nil then
		curve:AddPoint(0.0, CreateColor(1, 0, 0, 1))
		curve:AddPoint(0.1, CreateColor(1, 0, 0, 1))
		curve:AddPoint(0.2, CreateColor(1, 1, 0, 1))
		curve:AddPoint(0.3, CreateColor(0, 1, 0, 1))
		curve:AddPoint(1.0, CreateColor(0, 1, 0, 1))
		shared_time_color_curve = curve
		shared_time_color_prop = prop
	else
		prop = props and props.RemainingDuration
		if prop == nil then
			prop = 0
		end
		curve:AddPoint(0,  CreateColor(1, 0, 0, 1))
		curve:AddPoint(5,  CreateColor(1, 1, 0, 1))
		curve:AddPoint(15, CreateColor(0, 1, 0, 1))
		shared_time_color_curve = curve
		shared_time_color_prop = prop
	end

	return shared_time_color_curve, shared_time_color_prop
end

local function build_duration_text_opts(color_by_time)
	local fmt = get_duration_formatter()
	local opts
	if C_DurationUtil and C_DurationUtil.CreateDurationTextBinding then
		local ok, binding = pcall(C_DurationUtil.CreateDurationTextBinding)
		if ok and binding then
			if fmt and binding.SetFormatter then
				pcall(binding.SetFormatter, binding, fmt)
			end
			if binding.SetUpdateInterval then
				pcall(binding.SetUpdateInterval, binding, 0.2)
			end
			opts = { binding = binding }
		end
	end
	if not opts then
		opts = fmt and { textFormatter = fmt } or {}
	end
	if color_by_time then
		local curve, prop = get_time_color_curve()
		if curve then
			opts.textColor = { curve = curve, property = prop }
		end
	end
	return opts
end

local function set_duration_text_safe(button, fs, opts)
	if not button.SetDurationText then
		return false
	end
	if pcall(button.SetDurationText, button, fs, opts) then
		return true
	end
	if opts.textColor ~= nil then
		opts.textColor = nil
		if pcall(button.SetDurationText, button, fs, opts) then
			return true
		end
	end
	if pcall(button.SetDurationText, button, fs, {}) then
		return true
	end
	return false
end

local function get_dispel_color_map()
	local type_colors = PitBull4_Aura.db.profile.global.colors.type
	if not type_colors or not CreateColor then
		return nil, ""
	end

	local fp_parts = {}
	for i = 1, #DISPEL_KEYS do
		local key = DISPEL_KEYS[i]
		local c = type_colors[key] or type_colors["nil"]
		local r = clamp_channel(c and c[1], 1)
		local g = clamp_channel(c and c[2], 0)
		local b = clamp_channel(c and c[3], 0)
		local a = clamp_channel(c and c[4], 1)
		fp_parts[i] = string_format("%.3f,%.3f,%.3f,%.3f", r, g, b, a)
	end
	local fp = table.concat(fp_parts, ";")

	if cached_dispel_color_map and cached_dispel_color_fp == fp then
		return cached_dispel_color_map, fp
	end

	local map = {}
	for i = 1, #DISPEL_KEYS do
		local key = DISPEL_KEYS[i]
		local c = type_colors[key] or type_colors["nil"]
		local r = clamp_channel(c and c[1], 1)
		local g = clamp_channel(c and c[2], 0)
		local b = clamp_channel(c and c[3], 0)
		local a = clamp_channel(c and c[4], 1)
		map[key] = CreateColor(r, g, b, a)
	end

	cached_dispel_color_map = map
	cached_dispel_color_fp = fp
	return map, fp
end

local function get_dispel_preserve_style()
	local style_enum = Enum and Enum.CustomAuraButtonDispelTypeTextureStyle
	if style_enum and style_enum.PreserveAsset ~= nil then
		return style_enum.PreserveAsset
	end
	local legacy = (Enum and Enum.CustomAuraButtonBorderStyle) or _G.AuraButtonBorderStyle
	if legacy and legacy.Color ~= nil then
		return legacy.Color
	end
	return nil
end

function PitBull4_Aura:InvalidateAuraContainerColors()
	cached_dispel_color_map = nil
	cached_dispel_color_fp = nil
end

--- Feature detection: loads Blizzard_AuraContainer on demand and verifies
-- CustomAuraContainerTemplate / AuraContainer creation works.
function PitBull4_Aura:UsesAuraContainer()
	if aura_container_supported ~= nil then
		return aura_container_supported
	end

	local AddOns = Compat.AddOns
	if AddOns and AddOns.IsAddOnLoaded and AddOns.LoadAddOn then
		if not AddOns.IsAddOnLoaded("Blizzard_AuraContainer") then
			pcall(AddOns.LoadAddOn, "Blizzard_AuraContainer")
		end
	end

	local ok, probe = pcall(CreateFrame, "AuraContainer", nil, UIParent, "CustomAuraContainerTemplate")
	if ok and probe and probe.AddAuraGroup and probe.SetUnit and probe.UpdateAllAuras then
		probe:Hide()
		pcall(probe.SetUnit, probe, nil)
		aura_container_supported = true
	else
		aura_container_supported = false
	end

	return aura_container_supported
end

-- Apply PitBull4 visual styling, fonts, borders, cooldown flags, tooltips, and
-- click/cancel settings to a single AuraContainer button.
-- When is_init is false, caller MUST have verified not are_auras_secret().
local function apply_button_style(button, d, cd, is_init)
	local frame = cd.frame
	local db = cd.db
	if not frame or not db then
		return true
	end

	local is_buff = d.is_buff
	local who = d.who
	local rule = who .. "_" .. (is_buff and "buffs" or "debuffs")
	local size = (who == "other") and cd.other_size or cd.my_size
	if not size or size <= 0 then
		size = 16
	end

	local ok_all = true

	-- Physical size (engine flow layout only anchors; 0x0 without SetSize).
	if d.width ~= size or d.height ~= size then
		local ok_sz = pcall(button.SetSize, button, size, size)
		if ok_sz then
			d.width = size
			d.height = size
		else
			ok_all = false
		end
	end

	-- Icon zoom.
	local zoom = db.zoom_aura and true or false
	if d.zoom ~= zoom then
		if zoom then
			d.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		else
			d.icon:SetTexCoord(0, 1, 0, 1)
		end
		d.zoom = zoom
	end

	-- Cooldown swipe & OmniCC suppression.
	-- Keep SetDurationCooldown always registered so SetDurationText keeps its
	-- duration source; hide swipe via SetDrawSwipe(false).
	local show_cooldown = db.cooldown[rule] and true or false
	local show_cooldown_text = db.cooldown_text[rule] and true or false
	d.cooldown.noCooldownCount = db.suppress_occ or nil
	if d.cooldown.SetDrawSwipe then
		d.cooldown:SetDrawSwipe(show_cooldown)
	end
	if d.cooldown.SetDrawEdge then
		d.cooldown:SetDrawEdge(false)
	end
	d.cooldown:SetHideCountdownNumbers(true)

	-- Stack count font & anchor (anchored to text_carrier, never directly to button).
	local texts = db.texts[rule]
	local count_db = texts.count
	local count_font, count_size = frame:GetFont(count_db.font, count_db.size)
	local count_anchor = count_db.anchor
	local count_color = count_db.color
	local count_fp = string_format(
		"%s|%.2f|%s|%.1f|%.1f|%.2f,%.2f,%.2f,%.2f",
		count_font or "", count_size or 10, count_anchor or "BOTTOMRIGHT",
		count_db.offset_x or 0, count_db.offset_y or 0,
		count_color[1] or 1, count_color[2] or 1, count_color[3] or 1, count_color[4] or 1
	)
	if d.count_fp ~= count_fp then
		d.count_text:SetFont(count_font, count_size, "OUTLINE")
		d.count_text:ClearAllPoints()
		d.count_text:SetPoint(count_anchor, d.text_carrier, count_anchor, count_db.offset_x or 0, count_db.offset_y or 0)
		d.count_text:SetTextColor(count_color[1], count_color[2], count_color[3], count_color[4])
		d.count_fp = count_fp
	end

	-- Duration text font, anchor, color, and visibility.
	local cd_db = texts.cooldown_text
	local cd_font, cd_size = frame:GetFont(cd_db.font, cd_db.size)
	local cd_anchor = cd_db.anchor
	local cd_color = cd_db.color
	local color_by_time = cd_db.color_by_time and true or false
	local cd_fp = string_format(
		"%s|%.2f|%s|%.1f|%.1f|%.2f,%.2f,%.2f,%.2f|%d",
		cd_font or "", cd_size or 10, cd_anchor or "TOP",
		cd_db.offset_x or 0, cd_db.offset_y or 0,
		cd_color[1] or 1, cd_color[2] or 1, cd_color[3] or 1, cd_color[4] or 1,
		color_by_time and 1 or 0
	)
	if d.cd_fp ~= cd_fp then
		d.duration_text:SetFont(cd_font, cd_size, "OUTLINE")
		d.duration_text:ClearAllPoints()
		d.duration_text:SetPoint(cd_anchor, d.text_carrier, cd_anchor, cd_db.offset_x or 0, cd_db.offset_y or 0)
		if not color_by_time then
			d.duration_text:SetTextColor(cd_color[1], cd_color[2], cd_color[3], cd_color[4])
		end
		-- Rebind SetDurationText if color_by_time changed after initial registration.
		if not is_init and d.color_by_time ~= color_by_time then
			local opts = build_duration_text_opts(color_by_time)
			if not set_duration_text_safe(button, d.duration_text, opts) then
				ok_all = false
			end
		end
		d.color_by_time = color_by_time
		d.cd_fp = cd_fp
	end
	d.duration_text:SetShown(show_cooldown_text)

	-- Borders: static border on border_host, engine dispel border on dispel_holder (+4).
	local border_db
	if who == "weapon" then
		border_db = db.borders.weapon_buffs
	else
		border_db = db.borders[rule][cd.is_friend and "friend" or "enemy"]
	end

	local want_dispel = false
	local dispel_map, dispel_fp
	local clear_fn = button.ClearDispelTypeTextures or button.ClearAuraBorder
	local add_fn = button.AddDispelTypeTexture or button.SetAuraBorder
	local preserve_style = get_dispel_preserve_style()

	if border_db and border_db.enabled then
		local colors = PitBull4_Aura.db.profile.global.colors
		local color_type = border_db.color_type

		if color_type == "type" then
			local none_color = colors.type["nil"] or { 1, 0, 0, 1 }
			d.border:Show()
			d.border:SetVertexColor(
				clamp_channel(none_color[1], 1),
				clamp_channel(none_color[2], 0),
				clamp_channel(none_color[3], 0),
				clamp_channel(none_color[4], 1)
			)
			if add_fn and preserve_style ~= nil then
				want_dispel = true
				dispel_map, dispel_fp = get_dispel_color_map()
			end
		elseif color_type == "caster" then
			local caster_color = colors.caster[who] or colors.caster.other or { 1, 0, 0, 1 }
			d.border:Show()
			d.border:SetVertexColor(
				clamp_channel(caster_color[1], 1),
				clamp_channel(caster_color[2], 0),
				clamp_channel(caster_color[3], 0),
				clamp_channel(caster_color[4], 1)
			)
		elseif color_type == "custom" and border_db.custom_color then
			local cc = border_db.custom_color
			d.border:Show()
			d.border:SetVertexColor(
				clamp_channel(cc[1], 1),
				clamp_channel(cc[2], 0),
				clamp_channel(cc[3], 0),
				clamp_channel(cc[4], 1)
			)
		elseif color_type == "weapon" then
			d.border:Show()
			d.border:SetVertexColor(0.64, 0.21, 0.93, 1)
		else
			d.border:Show()
			d.border:SetVertexColor(1, 0, 0, 1)
		end
	else
		d.border:Hide()
	end

	local dispel_key = want_dispel and ((is_buff and "B:" or "D:") .. (dispel_fp or "")) or ""
	if d.dispel_on ~= want_dispel or (want_dispel and d.dispel_key ~= dispel_key) then
		if want_dispel then
			local proceed = true
			if d.dispel_on and clear_fn then
				proceed = pcall(clear_fn, button) and true or false
			end
			if proceed then
				local opts = {
					style = preserve_style,
					showWhenHarmful = not is_buff,
					showWhenHelpful = is_buff,
					customDispelColorMap = dispel_map,
				}
				if pcall(add_fn, button, d.dispel_border, opts) then
					d.dispel_on = true
					d.dispel_key = dispel_key
				else
					if clear_fn then
						pcall(clear_fn, button)
					end
					d.dispel_on = false
					d.dispel_key = nil
					ok_all = false
				end
			else
				ok_all = false
			end
		else
			if d.dispel_on then
				if clear_fn and pcall(clear_fn, button) then
					d.dispel_on = false
					d.dispel_key = nil
					d.dispel_border:Hide()
				else
					ok_all = false
				end
			else
				d.dispel_border:Hide()
			end
		end
	end

	-- Mouse, tooltips, and player-buff right-click cancel.
	-- CRITICAL ordering: tooltip setters re-arm mouse clicks/motion as a side
	-- effect, so SetMouseMotionEnabled and SetMouseClickEnabled MUST run AFTER.
	local click_through = cd.click_through and true or false
	local can_cancel = (is_buff and cd.unit == "player" and not click_through and who ~= "weapon") and true or false
	local mouse_fp = (click_through and "0" or "1") .. (can_cancel and "1" or "0")
	if d.mouse_fp ~= mouse_fp then
		local mouse_ok = true
		if not click_through then
			if button.SetHideTooltipInCombat then
				if not pcall(button.SetHideTooltipInCombat, button, false) then
					mouse_ok = false
				end
			end
			if button.SetTooltipAnchorPoint then
				if not pcall(button.SetTooltipAnchorPoint, button, "ANCHOR_BOTTOMRIGHT") then
					mouse_ok = false
				end
			end
			if button.SetMouseMotionEnabled then
				if not pcall(button.SetMouseMotionEnabled, button, true) then
					mouse_ok = false
				end
			end
			if can_cancel then
				if button.SetMouseClickEnabled then
					if not pcall(button.SetMouseClickEnabled, button, true) then
						mouse_ok = false
					end
				end
				if button.SetCancelAuraButtons then
					if not pcall(button.SetCancelAuraButtons, button, "RightButtonUp") then
						mouse_ok = false
					end
				end
			else
				if button.SetMouseClickEnabled then
					if not pcall(button.SetMouseClickEnabled, button, false) then
						mouse_ok = false
					end
				end
			end
		else
			if button.SetMouseMotionEnabled then
				if not pcall(button.SetMouseMotionEnabled, button, false) then
					mouse_ok = false
				end
			end
			if button.SetMouseClickEnabled then
				if not pcall(button.SetMouseClickEnabled, button, false) then
					mouse_ok = false
				end
			end
		end

		if mouse_ok then
			d.mouse_fp = mouse_fp
		else
			ok_all = false
		end
	end

	return ok_all
end

-- Creates an initializeFrame callback for one (container, who) group.
-- Called only when adding a group or enchantment (add-only, 2-3 times per container).
local function make_button_initializer(container, is_buff, who)
	return function(button)
		local cd = container_data[container]
		local d = {}
		button_data[button] = d
		d.container = container
		d.is_buff = is_buff
		d.who = who

		if cd then
			cd.buttons[button] = true
		end

		-- Create all child regions and assign fonts BEFORE any button:Set*
		-- registration (each Set* immediately runs UpdateAuraDisplay).
		d.icon = button:CreateTexture(nil, "ARTWORK")
		d.icon:SetAllPoints(button)

		d.cooldown = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
		d.cooldown:SetAllPoints(button)
		d.cooldown:SetReverse(true)
		d.cooldown:SetHideCountdownNumbers(true)

		d.border_host = CreateFrame("Frame", nil, button)
		d.border_host:SetAllPoints(button)
		d.border_host:SetFrameLevel(d.cooldown:GetFrameLevel() + 1)
		d.border_host:EnableMouse(false)

		d.border = d.border_host:CreateTexture(nil, "BORDER")
		d.border:SetAllPoints(d.border_host)
		d.border:SetTexture(BORDER_PATH)

		d.dispel_holder = CreateFrame("Frame", nil, button)
		d.dispel_holder:SetAllPoints(button)
		d.dispel_holder:SetFrameLevel(d.border_host:GetFrameLevel() + 4)
		d.dispel_holder:EnableMouse(false)

		d.dispel_border = d.dispel_holder:CreateTexture(nil, "BORDER")
		d.dispel_border:SetAllPoints(d.dispel_holder)
		d.dispel_border:SetTexture(BORDER_PATH)
		d.dispel_border:SetVertexColor(1, 1, 1, 1)
		d.dispel_border:Hide()

		d.text_carrier = CreateFrame("Frame", nil, button)
		d.text_carrier:SetAllPoints(button)
		d.text_carrier:SetFrameLevel(d.border_host:GetFrameLevel() + 5)
		d.text_carrier:EnableMouse(false)

		d.count_text = d.text_carrier:CreateFontString(nil, "OVERLAY")
		d.count_text:SetShadowColor(0, 0, 0, 1)
		d.count_text:SetShadowOffset(0.8, -0.8)

		d.duration_text = d.text_carrier:CreateFontString(nil, "OVERLAY")
		d.duration_text:SetShadowColor(0, 0, 0, 1)
		d.duration_text:SetShadowOffset(0.8, -0.8)

		-- Apply initial styling (fonts, sizes, borders, tooltips, clicks).
		if cd then
			apply_button_style(button, d, cd, true)
		end

		-- Register regions with the native AuraContainer button.
		if button.SetIcon then
			button:SetIcon(d.icon)
		end
		if button.SetDurationCooldown then
			button:SetDurationCooldown(d.cooldown)
		end
		if button.SetApplicationCount then
			button:SetApplicationCount(d.count_text, {})
		end
		local duration_opts = build_duration_text_opts(d.color_by_time)
		set_duration_text_safe(button, d.duration_text, duration_opts)
	end
end

local function restyle_container_buttons(container, cd)
	if are_auras_secret() then
		cd.pending_restyle = true
		pending_restyle_containers[container] = true
		return
	end

	local all_ok = true
	for button in pairs(cd.buttons) do
		local d = button_data[button]
		if d then
			if not apply_button_style(button, d, cd, false) then
				all_ok = false
			end
		end
	end

	if all_ok then
		cd.pending_restyle = nil
		pending_restyle_containers[container] = nil
	else
		cd.pending_restyle = true
		pending_restyle_containers[container] = true
	end
end

local function set_group_cap(container, key, cap)
	local has_enabled = container.SetAuraGroupEnabled ~= nil
	if cap > 0 then
		if has_enabled then
			pcall(container.SetAuraGroupEnabled, container, key, true)
		end
		if container.SetAuraGroupMaxFrameCount then
			pcall(container.SetAuraGroupMaxFrameCount, container, key, cap)
		end
	else
		if container.SetAuraGroupMaxFrameCount then
			pcall(container.SetAuraGroupMaxFrameCount, container, key, 0)
		end
		if has_enabled then
			pcall(container.SetAuraGroupEnabled, container, key, false)
		end
	end
end

local function get_or_create_container(frame, is_buff)
	local field = is_buff and "aura_buff_container" or "aura_debuff_container"
	local container = frame[field]
	if container then
		return container, container_data[container]
	end

	local ok, created = pcall(CreateFrame, "AuraContainer", nil, frame, "CustomAuraContainerTemplate")
	if not ok or not created then
		return nil, nil
	end

	-- Mandatory upfront geometry so the engine's OnUpdate layout pass drains.
	created:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 0, 0)
	created:SetSize(1, 1)

	local cd = {
		frame = frame,
		is_buff = is_buff,
		unit = nil,
		buttons = setmetatable({}, { __mode = "k" }),
		enchants_added = false,
	}
	container_data[created] = cd
	active_containers[created] = true
	frame[field] = created

	return created, cd
end

local function build_rule_style_fp(frame, db, rule, is_friend, colors)
	local texts = db.texts[rule]
	local count_db = texts.count
	local cd_db = texts.cooldown_text
	local count_font, count_size = frame:GetFont(count_db.font, count_db.size)
	local cd_font, cd_size = frame:GetFont(cd_db.font, cd_db.size)
	local border_db = (rule == "weapon_buffs")
		and db.borders.weapon_buffs
		or db.borders[rule][is_friend and "friend" or "enemy"]
	local cc = border_db and border_db.custom_color
	local caster_key = (rule == "my_buffs" or rule == "my_debuffs") and "my" or "other"
	local caster_c = colors and colors.caster and colors.caster[caster_key]
	return string_format(
		"%d|%d|%s|%.2f|%s|%.1f,%.1f|%.2f,%.2f,%.2f,%.2f|%s|%.2f|%s|%.1f,%.1f|%.2f,%.2f,%.2f,%.2f|%d|%d|%s|%.2f,%.2f,%.2f,%.2f|%.2f,%.2f,%.2f,%.2f",
		db.cooldown[rule] and 1 or 0,
		db.cooldown_text[rule] and 1 or 0,
		count_font or "", count_size or 0, count_db.anchor or "",
		count_db.offset_x or 0, count_db.offset_y or 0,
		count_db.color[1] or 1, count_db.color[2] or 1, count_db.color[3] or 1, count_db.color[4] or 1,
		cd_font or "", cd_size or 0, cd_db.anchor or "",
		cd_db.offset_x or 0, cd_db.offset_y or 0,
		cd_db.color[1] or 1, cd_db.color[2] or 1, cd_db.color[3] or 1, cd_db.color[4] or 1,
		cd_db.color_by_time and 1 or 0,
		(border_db and border_db.enabled) and 1 or 0,
		(border_db and border_db.color_type) or "",
		cc and cc[1] or 0, cc and cc[2] or 0, cc and cc[3] or 0, cc and cc[4] or 0,
		caster_c and caster_c[1] or 0, caster_c and caster_c[2] or 0, caster_c and caster_c[3] or 0, caster_c and caster_c[4] or 0
	)
end

local function compute_container_style_fp(frame, db, is_buff, is_friend, my_size, other_size, click_through, unit)
	local colors = PitBull4_Aura.db.profile.global.colors
	local _, dispel_fp = get_dispel_color_map()
	local none_c = colors and colors.type and colors.type["nil"]
	local my_rule = is_buff and "my_buffs" or "my_debuffs"
	local other_rule = is_buff and "other_buffs" or "other_debuffs"
	local can_cancel = (is_buff and unit == "player" and not click_through) and 1 or 0
	return string_format(
		"%.2f|%.2f|%d|%d|%d|%d|%d|%s|%.2f,%.2f,%.2f,%.2f|%s|%s|%s",
		my_size, other_size,
		db.zoom_aura and 1 or 0,
		db.suppress_occ and 1 or 0,
		click_through and 1 or 0,
		can_cancel,
		is_friend and 1 or 0,
		dispel_fp or "",
		none_c and none_c[1] or 1, none_c and none_c[2] or 0, none_c and none_c[3] or 0, none_c and none_c[4] or 1,
		build_rule_style_fp(frame, db, my_rule, is_friend, colors),
		build_rule_style_fp(frame, db, other_rule, is_friend, colors),
		is_buff and build_rule_style_fp(frame, db, "weapon_buffs", is_friend, colors) or ""
	)
end

local function configure_container(frame, db, is_buff)
	local container, cd = get_or_create_container(frame, is_buff)
	if not container or not cd then
		return
	end

	local unit = frame.unit
	local cfg = is_buff and db.layout.buff or db.layout.debuff
	local class_db = frame.classification_db

	local offset_x = cfg.offset_x or 0
	local offset_y = cfg.offset_y or 0
	local anchor = cfg.anchor or (is_buff and "BOTTOMLEFT" or "BOTTOMRIGHT")
	local side = cfg.side or "BOTTOM"
	local growth = cfg.growth or (is_buff and "right_down" or "left_down")

	if class_db then
		if class_db.horizontal_mirror then
			anchor = horizontal_mirrored_point[anchor]
			side = horizontal_mirrored_point[side]
			growth = horizontal_mirrored_growth[growth]
			offset_x = -offset_x
		end
		if class_db.vertical_mirror then
			anchor = vertical_mirrored_point[anchor]
			side = vertical_mirrored_point[side]
			growth = vertical_mirrored_growth[growth]
			offset_y = -offset_y
		end
	end

	local point = GET_CONTROL_POINT[anchor .. "_" .. side] or "TOPLEFT"
	local g_info = GROWTH_MAP[growth] or GROWTH_MAP.right_down
	local is_vertical = g_info[1]
	local h_name = g_info[2]
	local v_name = g_info[3]
	local flow_anchor = g_info[4]

	local width = cfg.width
	if cfg.width_type == "percent" then
		local side_width = is_vertical and frame:GetHeight() or frame:GetWidth()
		width = side_width * (cfg.width_percent or 0.5)
	end

	local element_spacing = is_vertical and (cfg.row_spacing or 0) or (cfg.col_spacing or 0)
	local line_spacing = is_vertical and (cfg.col_spacing or 0) or (cfg.row_spacing or 0)

	local my_size = cfg.my_size or 16
	local other_size = cfg.size or 16
	if cfg.size_to_fit and width and width > 0 then
		local my_rowcount = math_floor(width / (my_size + element_spacing))
		local other_rowcount = math_floor(width / (other_size + element_spacing))
		if my_rowcount > 0 then
			my_size = my_size * width / ((my_size + element_spacing) * my_rowcount)
		end
		if other_rowcount > 0 then
			other_size = other_size * width / ((other_size + element_spacing) * other_rowcount)
		end
	end

	local max_count = is_buff and (db.max_buffs or 0) or (db.max_debuffs or 0)
	local is_friend = unit and SafeBoolean(UnitIsFriend("player", unit), false) or false
	local click_through = (db.click_through or (class_db and class_db.click_through)) and true or false
	local frame_level = frame:GetFrameLevel() + (cfg.frame_level or 9)

	-- Update container_data BEFORE AddAuraGroup so initializeFrame sees live state.
	local prev_unit = cd.unit

	cd.db = db
	cd.is_friend = is_friend
	cd.my_size = my_size
	cd.other_size = other_size
	cd.click_through = click_through

	-- Container anchor & frame level.
	local anchor_fp = string_format("%s|%s|%.1f|%.1f|%d", point, anchor, offset_x, offset_y, frame_level)
	if cd.anchor_fp ~= anchor_fp then
		container:ClearAllPoints()
		container:SetPoint(point, frame, anchor, offset_x, offset_y)
		container:SetFrameLevel(frame_level)
		cd.anchor_fp = anchor_fp
	end

	-- Flow layout settings.
	local max_line_size = (width and width > 0) and (width + 0.4) or nil
	local flow_fp = string_format(
		"%s|%s|%s|%d|%.2f",
		flow_anchor, h_name, v_name, is_vertical and 1 or 0, max_line_size or -1
	)
	if cd.flow_fp ~= flow_fp then
		local set_anchor = container.SetFlowLayoutAnchorPoint or container.SetAuraLayoutAnchorPoint
		if set_anchor then
			pcall(set_anchor, container, flow_anchor)
		end

		local AnchorUtil = _G.AnchorUtil
		local flow_dir = AnchorUtil and AnchorUtil.FlowDirection
		local set_growth = container.SetFlowLayoutGrowthDirection or container.SetAuraLayoutGrowthDirection
		if set_growth and flow_dir then
			pcall(set_growth, container, flow_dir[h_name], flow_dir[v_name])
		end

		local flow_axis = AnchorUtil and AnchorUtil.FlowAxis
		if container.SetFlowLayoutAxis and flow_axis then
			pcall(container.SetFlowLayoutAxis, container, is_vertical and flow_axis.Vertical or flow_axis.Horizontal)
		end

		local set_max_line = container.SetFlowLayoutMaximumLineSize or container.SetAuraLayoutRowWidth
		if set_max_line then
			pcall(set_max_line, container, max_line_size)
		end

		local set_padding = container.SetFlowLayoutPadding or container.SetAuraLayoutPadding
		if set_padding then
			pcall(set_padding, container, 0, 0, 0, 0)
		end

		cd.flow_fp = flow_fp
	end

	-- Sort method & direction.
	local SortMethod = _G.AuraContainerSortMethod
	local SortDirection = _G.AuraContainerSortDirection
	local sort_method = cfg.sort
		and ((SortMethod and SortMethod.Default) or 1)
		or ((SortMethod and (SortMethod.Unsorted or SortMethod.Default)) or 1)
	local sort_direction = cfg.reverse
		and ((SortDirection and SortDirection.Reverse) or 2)
		or ((SortDirection and SortDirection.Normal) or 1)

	local my_layout = {
		elementWidth = my_size,
		elementHeight = my_size,
		elementSpacing = element_spacing,
		lineSpacing = line_spacing,
		groupLineSpacing = line_spacing,
		layoutIndex = 0,
	}
	local other_layout = {
		elementWidth = other_size,
		elementHeight = other_size,
		elementSpacing = element_spacing,
		lineSpacing = line_spacing,
		groupLineSpacing = line_spacing,
		layoutIndex = 1,
	}

	local my_filter = is_buff and "HELPFUL|PLAYER" or "HARMFUL|PLAYER"
	local other_filter = is_buff and "HELPFUL|!PLAYER" or "HARMFUL|!PLAYER"

	-- Bind unit before AddAuraGroup if needed, or update right after.
	local unit_changed = (prev_unit ~= unit)
	if unit_changed then
		cd.unit = unit
	end

	-- ADD-ONLY groups: "my" (layoutIndex 0) and "other" (layoutIndex 1).
	local groups_fp = string_format(
		"%d|%.2f|%.2f|%.2f|%.2f|%d|%d",
		max_count, my_size, other_size, element_spacing, line_spacing, sort_method, sort_direction
	)

	if not container:HasAuraGroup("my") then
		pcall(container.AddAuraGroup, container, "my", my_filter, {
			maxFrameCount = max_count,
			sortMethod = sort_method,
			sortDirection = sort_direction,
			initializeFrame = make_button_initializer(container, is_buff, "my"),
			layout = my_layout,
		})
	elseif cd.groups_fp ~= groups_fp then
		set_group_cap(container, "my", max_count)
		if container.SetAuraGroupLayout then
			pcall(container.SetAuraGroupLayout, container, "my", my_layout)
		end
		if container.SetAuraGroupSortMethod then
			pcall(container.SetAuraGroupSortMethod, container, "my", sort_method, sort_direction)
		end
	end

	if not container:HasAuraGroup("other") then
		pcall(container.AddAuraGroup, container, "other", other_filter, {
			maxFrameCount = max_count,
			sortMethod = sort_method,
			sortDirection = sort_direction,
			initializeFrame = make_button_initializer(container, is_buff, "other"),
			layout = other_layout,
		})
	elseif cd.groups_fp ~= groups_fp then
		set_group_cap(container, "other", max_count)
		if container.SetAuraGroupLayout then
			pcall(container.SetAuraGroupLayout, container, "other", other_layout)
		end
		if container.SetAuraGroupSortMethod then
			pcall(container.SetAuraGroupSortMethod, container, "other", sort_method, sort_direction)
		end
	end

	-- Weapon enchants on player buff container.
	if is_buff and unit == "player" and db.enabled_weapons then
		local EnchantSlot = _G.AuraContainerItemEnchantmentSlot
		if container.AddItemEnchantment and EnchantSlot then
			if not cd.enchants_added then
				local init_weapon = make_button_initializer(container, true, "weapon")
				for i = 1, #ENCHANT_SLOT_NAMES do
					local slot = EnchantSlot[ENCHANT_SLOT_NAMES[i]]
					if slot ~= nil then
						pcall(container.AddItemEnchantment, container, slot, {
							initializeFrame = init_weapon,
							hidePermanent = true,
						})
					end
				end
				local EnchantSort = _G.AuraContainerItemEnchantmentSortMethod
				if container.SetItemEnchantmentSortMethod and EnchantSort and SortDirection then
					pcall(
						container.SetItemEnchantmentSortMethod,
						container,
						EnchantSort.Slot,
						SortDirection.Reverse
					)
				end
				cd.enchants_added = true
			end
			if container.SetItemEnchantmentEnabled then
				pcall(container.SetItemEnchantmentEnabled, container, true)
			end
			if cd.groups_fp ~= groups_fp and container.SetItemEnchantmentLayout then
				local Placement = _G.CustomAuraContainerItemEnchantmentPlacement
				pcall(container.SetItemEnchantmentLayout, container, {
					elementWidth = my_size,
					elementHeight = my_size,
					elementSpacing = element_spacing,
					lineSpacing = line_spacing,
					groupLineSpacing = line_spacing,
					placement = Placement and Placement.BeforeAuraGroups or 0,
				})
			end
		end
	elseif cd.enchants_added and container.SetItemEnchantmentEnabled then
		pcall(container.SetItemEnchantmentEnabled, container, false)
	end

	cd.groups_fp = groups_fp

	-- Restyle existing buttons when any style/layout/unit/color option changed
	-- (or when a previous restyle was deferred during secret-aura lockdown).
	local style_fp = compute_container_style_fp(
		frame, db, is_buff, is_friend, my_size, other_size, click_through, unit
	)
	local needs_restyle = cd.pending_restyle
		or cd.force_restyle
		or (cd.style_fp ~= nil and cd.style_fp ~= style_fp)

	cd.style_fp = style_fp
	if needs_restyle then
		cd.force_restyle = nil
		restyle_container_buttons(container, cd)
	end

	-- Bind unit and prime auras.
	local was_shown = container:IsShown()
	if unit_changed or not was_shown then
		pcall(container.SetUnit, container, unit)
		container:Show()
		pcall(container.UpdateAllAuras, container)
	end
end

local function hide_container(container)
	if not container then
		return
	end
	local cd = container_data[container]
	container:Hide()
	pcall(container.SetUnit, container, nil)
	if cd then
		cd.unit = nil
	end
end

function PitBull4_Aura:HideAuraContainers(frame)
	hide_container(frame.aura_buff_container)
	hide_container(frame.aura_debuff_container)
	if self.HideHighlightContainer then
		self:HideHighlightContainer(frame)
	end
end

PitBull4_Aura.ClearAuraContainers = PitBull4_Aura.HideAuraContainers

function PitBull4_Aura:MarkAllContainersDirtyStyle()
	for container in pairs(active_containers) do
		local cd = container_data[container]
		if cd then
			cd.force_restyle = true
		end
	end
	if self.MarkAllHighlightContainersDirtyStyle then
		self:MarkAllHighlightContainersDirtyStyle()
	end
end

function PitBull4_Aura:UpdateAuraContainers(frame)
	local db = self:GetLayoutDB(frame)
	local unit = frame.unit
	if not db.enabled or not unit then
		self:HideAuraContainers(frame)
		if frame.aura_highlight then
			frame.aura_highlight = frame.aura_highlight:Delete()
		end
		return
	end

	if db.enabled_buffs then
		configure_container(frame, db, true)
	else
		hide_container(frame.aura_buff_container)
	end

	if db.enabled_debuffs then
		configure_container(frame, db, false)
	else
		hide_container(frame.aura_debuff_container)
	end

	if db.highlight then
		if frame.aura_highlight then
			frame.aura_highlight = frame.aura_highlight:Delete()
		end
		if self.UpdateHighlightContainer then
			self:UpdateHighlightContainer(frame, db)
		end
	else
		if self.HideHighlightContainer then
			self:HideHighlightContainer(frame)
		end
		if frame.aura_highlight then
			frame.aura_highlight = frame.aura_highlight:Delete()
		end
	end
end

-- Refresh AuraContainers bound to a specific unit (or matching prefix).
local function refresh_containers_for_unit(target_unit)
	for container in pairs(active_containers) do
		local cd = container_data[container]
		if cd and cd.unit == target_unit and container:IsShown() then
			pcall(container.UpdateAllAuras, container)
		end
	end
	if PitBull4_Aura.RefreshHighlightContainersForUnit then
		PitBull4_Aura:RefreshHighlightContainersForUnit(target_unit)
	end
end

function PitBull4_Aura:RefreshDynamicUnitContainers(event, arg1)
	if not self:UsesAuraContainer() then
		return
	end
	if event == "PLAYER_TARGET_CHANGED" then
		refresh_containers_for_unit("target")
		refresh_containers_for_unit("targettarget")
	elseif event == "PLAYER_FOCUS_CHANGED" then
		refresh_containers_for_unit("focus")
		refresh_containers_for_unit("focustarget")
	elseif event == "UNIT_PET" then
		if SafeString(arg1) == "player" then
			refresh_containers_for_unit("pet")
			refresh_containers_for_unit("pettarget")
		end
	elseif event == "INSTANCE_ENCOUNTER_ENGAGE_UNIT" then
		for i = 1, 5 do
			refresh_containers_for_unit("boss" .. i)
		end
	end
end

function PitBull4_Aura:DrainDeferredContainerRestyles()
	if not self:UsesAuraContainer() or are_auras_secret() then
		return
	end
	for container in pairs(pending_restyle_containers) do
		local cd = container_data[container]
		if cd then
			restyle_container_buttons(container, cd)
		else
			pending_restyle_containers[container] = nil
		end
	end
	if self.DrainDeferredHighlightRestyles then
		self:DrainDeferredHighlightRestyles()
	end
end

-- WoW Forever (1.60.1) stale-aura ghost bug workaround (PR #3710):
-- On "player", an aura replaced by a new copy can skip removal and leave a
-- ghost icon. Probe older instanceIDs of the same name on addedAuras and
-- call UpdateAllAuras() when a stale instance is detected.
function PitBull4_Aura:HandlePlayerStaleAuras(unit, update_info)
	if unit ~= "player" or not self:UsesAuraContainer() or are_auras_secret() then
		return
	end
	if type(update_info) ~= "table" or not IsTableAccessible(update_info) then
		return
	end

	if SafeBoolean(update_info.isFullUpdate, false) then
		wipe(player_auras_by_name)
		return
	end

	local removed = update_info.removedAuraInstanceIDs
	if type(removed) == "table" and IsTableAccessible(removed) then
		for i = 1, #removed do
			local removed_id = SafeNumber(removed[i])
			if removed_id then
				for _, ids in pairs(player_auras_by_name) do
					ids[removed_id] = nil
				end
			end
		end
	end

	local added = update_info.addedAuras
	if type(added) ~= "table" or not IsTableAccessible(added) then
		return
	end

	local needs_refresh = false
	for i = 1, #added do
		local aura = added[i]
		if type(aura) == "table" and IsTableAccessible(aura) then
			local name = SafeString(aura.name)
			local instance_id = SafeNumber(aura.auraInstanceID)
			if name and instance_id then
				local tracked = player_auras_by_name[name]
				if not tracked then
					tracked = {}
					player_auras_by_name[name] = tracked
				else
					for old_id in pairs(tracked) do
						if old_id ~= instance_id and GetAuraDataByAuraInstanceID then
							local ok, existing = pcall(GetAuraDataByAuraInstanceID, "player", old_id)
							if ok and existing == nil then
								tracked[old_id] = nil
								needs_refresh = true
							end
						end
					end
				end
				tracked[instance_id] = true
			end
		end
	end

	if needs_refresh then
		refresh_containers_for_unit("player")
	end
end
