-- Highlight.lua : Code to handle showing a highlight on a frame for an aura.

local PitBull4 = _G.PitBull4
local L = PitBull4.L

local PitBull4_Aura = PitBull4:GetModule("Aura")

local wipe = _G.table.wipe
local CreateFrame = _G.CreateFrame
local C_Secrets = _G.C_Secrets
local UnitClassBase = _G.UnitClassBase
local UnitRace = _G.UnitRace
local UnitIsFriend = _G.UnitIsFriend
local ShouldAurasBeSecret = C_Secrets and C_Secrets.ShouldAurasBeSecret
local pcall = _G.pcall
local pairs = _G.pairs
local next = _G.next
local type = _G.type
local string_format = string.format

local HighlightNormal_path = [[Interface\AddOns\PitBull4\Modules\Aura\HighlightNormal]]
local HighlightBorder_path = [[Interface\AddOns\PitBull4\Modules\Aura\HighlightBorder]]
local HighlightThinBorder_path = [[Interface\AddOns\PitBull4\Modules\Aura\HighlightThinBorder]]

-- Handle the results table used for tracking the priority of auras to highlight
local results, pool = {}, {}

local SafeDispelName = PitBull4_Aura.SafeDispelName
local NormalizeAuraEntry = PitBull4_Aura.NormalizeAuraEntry
local GetAuraDispelColorObject = PitBull4_Aura.GetAuraDispelColorObject
local SafeBoolean = PitBull4.Utils.SafeBoolean
local SafeString = PitBull4.Utils.SafeString
local C_Spell = PitBull4.Compat and PitBull4.Compat.Spell

local player_class = UnitClassBase and UnitClassBase("player") or nil
local _, player_race = UnitRace("player")
local POISON_CLEANSING_TOTEM_SPELL_ID = 383013

local function apply_highlight_color_obj(texture, color_obj)
	texture:SetVertexColor(color_obj:GetRGB())
end

local function new_result()
	local t = next(pool)
	if t then
		pool[t] = nil
	else
		t = {}
	end
	return t
end

local function del_result(t)
	wipe(t)
	pool[t] = true
	return nil
end

-- Clean the results table before starting a highlight filter
function PitBull4_Aura:HighlightFilterStart()
	for i = 1, #results do
		results[i] = del_result(results[i])
	end
end

-- Replacement iterator for use when auras aren't being displayed on
-- a frame we want to highlight.  Arguments mirror the update_auras()
-- function in Update.lua.  TODO: Make get_aura_list() in Update.lua
-- and this use the same iterator.
function PitBull4_Aura:HighlightFilterIterator(frame, db, is_buff)
	local unit = frame.unit
	if not unit then return end
	local filter = is_buff and "HELPFUL" or "HARMFUL"
	local id = 1
	local set_consolidate = PitBull4.wow_expansion < (LE_EXPANSION_LEGION or 6)

	-- Loop through the auras
	while true do
		local entry, is_secret = PitBull4_Aura.GetAccessibleAuraDataByIndex(unit, id, filter)
		if not entry then
			if is_secret then
				id = id + 1
			else
				-- No more accessible auras, break the outer loop.
				break
			end
		else
			entry = NormalizeAuraEntry(entry, id, set_consolidate, unit, is_buff)

			self:HighlightFilter(db, entry, frame)

			id = id + 1
		end
	end
end

-- Takes a single aura entry and runs the Highlight Filter on it.
-- Storing the results in the results table for use by SetHighlight()
-- later
function PitBull4_Aura:HighlightFilter(db, entry, frame)
	local highlight_filters = db.highlight_filters
	local highlight_filters_color_by_type = db.highlight_filters_color_by_type
	local highlight_filters_custom_color = db.highlight_filters_custom_color
	local dispel_type_colors = self.db.profile.global.colors.type

	-- Iterate the highlight filters
	for id = 1, #highlight_filters do
		local filter_name = highlight_filters[id]
		if filter_name and filter_name ~= "" then
			local filter = self:GetFilterDB(filter_name)
			if filter then
				-- Run the filter and capture the result
				local filter_func = self.filter_types[filter.filter_type].filter_func
				self._evaluating_highlight = true
				local ok, filter_result = pcall(filter_func, filter_name, entry, frame)
				self._evaluating_highlight = false
				if ok and SafeBoolean(filter_result, false) then
					-- Setup an entry in our result table
					local result = new_result()
					result.priority = id

					-- Determine the color for the match
					if highlight_filters_color_by_type[id] then
						if (entry.is_secret or entry.is_dispel_secret) and entry.unit and entry.raw_auraInstanceID ~= nil then
							result.color_obj = GetAuraDispelColorObject(entry.unit, entry.raw_auraInstanceID, dispel_type_colors)
						end
						local dispel_type = SafeDispelName(entry.dispelName) or "nil"
						local color = dispel_type_colors[dispel_type]
						if not color then
							color = dispel_type_colors["nil"]
						end
						result.color = color
					else
						result.color = highlight_filters_custom_color[id]
					end

					-- Add the entry
					results[#results + 1] = result
				end
			end
		end
	end
end

-- Sort the highlights to select the best possible match
local function result_sort(a, b)
	if not a then
		return false
	elseif not b then
		return true
	end

	local a_priority, b_priority = a.priority, b.priority
	if a_priority ~= b_priority then
		return a_priority < b_priority
	end
end


-- Handle displaying or removing the actual highlight based on the
-- contents of the results table.
function PitBull4_Aura:SetHighlight(frame, db)
	-- Sort the table first to ensure the first entry is the highest priority
	table.sort(results, result_sort)

	-- Grab the highlight to display.  TODO: Handle display of multiple highlights
	local result = results[1]

	local aura_highlight = frame.aura_highlight
	if result then
		-- Display the highlight
		if not aura_highlight then
			aura_highlight = PitBull4.Controls.MakeTexture(frame.overlay, "OVERLAY")
			frame.aura_highlight = aura_highlight
		end

		local highlight_style = db.highlight_style
		if highlight_style == "border" then
			aura_highlight:SetTexture(HighlightBorder_path)
		elseif highlight_style == "thinborder" then
			aura_highlight:SetTexture(HighlightThinBorder_path)
		else
			aura_highlight:SetTexture(HighlightNormal_path)
		end

		aura_highlight:SetBlendMode("ADD")
		aura_highlight:SetAlpha(0.75)
		aura_highlight:SetAllPoints(frame)
		local applied_secret_color = false
		if result.color_obj ~= nil then
			applied_secret_color = pcall(apply_highlight_color_obj, aura_highlight, result.color_obj)
		end
		if not applied_secret_color then
			aura_highlight:SetVertexColor(unpack(result.color, 1, 3))
		end
	else
		-- No highlight so remove one if we have one showing
		if aura_highlight then
			frame.aura_highlight = aura_highlight:Delete()
		end
	end
end

------------------------------------------------------------------------------
-- Native 12.1 / WoW Forever Blizzard_AuraContainer dispel highlight backend.
-- Runs ALWAYS (both in and out of combat) when PitBull4_Aura:UsesAuraContainer()
-- is true and not in Config Mode (frame.force_show).
------------------------------------------------------------------------------

local HIGHLIGHT_SLOTS = {
	{ key = "magic",   token = "Magic",   sublevel = 5, is_debuff_type = true,  is_buff_type = true  },
	{ key = "curse",   token = "Curse",   sublevel = 4, is_debuff_type = true,  is_buff_type = false },
	{ key = "disease", token = "Disease", sublevel = 3, is_debuff_type = true,  is_buff_type = false },
	{ key = "poison",  token = "Poison",  sublevel = 2, is_debuff_type = true,  is_buff_type = false },
	{ key = "enrage",  token = "Enrage",  sublevel = 1, is_debuff_type = false, is_buff_type = true  },
}

local NO_DISPEL_TYPES = { includeDispelTypes = {} }
local CANDIDATE_FILTERS = {}
for i = 1, #HIGHLIGHT_SLOTS do
	local token = HIGHLIGHT_SLOTS[i].token
	CANDIDATE_FILTERS[token] = { includeDispelTypes = { [token] = true } }
end

local FALLBACK_GROUP_LAYOUT = {
	elementWidth = 1,
	elementHeight = 1,
	elementSpacing = 0,
	lineSpacing = 0,
	groupLineSpacing = 0,
}

-- Weak-keyed state tables: never write fields onto Blizzard-owned AuraContainer
-- frames or slot buttons.
local highlight_container_data = setmetatable({}, { __mode = "k" })
local highlight_button_data = setmetatable({}, { __mode = "k" })
local active_highlight_containers = setmetatable({}, { __mode = "k" })
local pending_highlight_restyle = setmetatable({}, { __mode = "k" })

-- Reusable per-depth scratch tables for recursive filter classification.
local MAX_CLASSIFY_DEPTH = 6
local classify_scratch = {}
for d = 1, MAX_CLASSIFY_DEPTH + 1 do
	classify_scratch[d] = { types = {} }
end

local function are_auras_secret()
	if not ShouldAurasBeSecret then
		return false
	end
	local ok, secret = pcall(ShouldAurasBeSecret)
	return ok and SafeBoolean(secret, false) or false
end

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

local function get_highlight_texture_path(style)
	if style == "border" then
		return HighlightBorder_path
	elseif style == "thinborder" then
		return HighlightThinBorder_path
	end
	return HighlightNormal_path
end

local function has_shaman_poison_totem()
	if player_class ~= "SHAMAN" then
		return false
	end
	local can_dispel_player = PitBull4_Aura.can_dispel and PitBull4_Aura.can_dispel.player
	if can_dispel_player and can_dispel_player.Poison then
		return true
	end
	if C_Spell and C_Spell.IsPlayerSpell then
		return C_Spell.IsPlayerSpell(POISON_CLEANSING_TOTEM_SPELL_ID) and true or false
	end
	return false
end

local function reset_classify_out(out)
	out.impossible = false
	out.is_name_whitelist = false
	out.want_friend = true
	out.want_enemy = true
	out.want_buff = true
	out.want_debuff = true
	out.player_dispel_only = false
	out.player_purge_only = false
	out.has_types = false
	wipe(out.types)
end

local function copy_classify_out(dst, src)
	dst.impossible = src.impossible
	dst.is_name_whitelist = src.is_name_whitelist
	dst.want_friend = src.want_friend
	dst.want_enemy = src.want_enemy
	dst.want_buff = src.want_buff
	dst.want_debuff = src.want_debuff
	dst.player_dispel_only = src.player_dispel_only
	dst.player_purge_only = src.player_purge_only
	dst.has_types = src.has_types
	wipe(dst.types)
	if src.has_types then
		for k, v in pairs(src.types) do
			if v then
				dst.types[k] = true
			end
		end
	end
end

local function intersect_classify_out(dst, src)
	if dst.impossible or src.impossible then
		dst.impossible = true
		return
	end
	if src.is_name_whitelist then
		dst.is_name_whitelist = true
	end
	dst.want_friend = dst.want_friend and src.want_friend
	dst.want_enemy = dst.want_enemy and src.want_enemy
	dst.want_buff = dst.want_buff and src.want_buff
	dst.want_debuff = dst.want_debuff and src.want_debuff
	if (not dst.want_friend and not dst.want_enemy) or (not dst.want_buff and not dst.want_debuff) then
		dst.impossible = true
		return
	end
	if src.player_dispel_only then
		dst.player_dispel_only = true
	end
	if src.player_purge_only then
		dst.player_purge_only = true
	end
	if src.has_types then
		if not dst.has_types then
			dst.has_types = true
			for k, v in pairs(src.types) do
				if v then
					dst.types[k] = true
				end
			end
		else
			for k in pairs(dst.types) do
				if not src.types[k] then
					dst.types[k] = nil
				end
			end
		end
	end
end

local function union_classify_out(dst, src)
	if src.impossible or src.is_name_whitelist then
		return
	end
	if dst.impossible or dst.is_name_whitelist then
		copy_classify_out(dst, src)
		return
	end
	dst.want_friend = dst.want_friend or src.want_friend
	dst.want_enemy = dst.want_enemy or src.want_enemy
	dst.want_buff = dst.want_buff or src.want_buff
	dst.want_debuff = dst.want_debuff or src.want_debuff
	dst.player_dispel_only = dst.player_dispel_only and src.player_dispel_only
	dst.player_purge_only = dst.player_purge_only and src.player_purge_only
	if not dst.has_types or not src.has_types then
		dst.has_types = false
		wipe(dst.types)
	else
		for k, v in pairs(src.types) do
			if v then
				dst.types[k] = true
			end
		end
	end
end

-- Inspect a PitBull4 highlight filter definition (including Meta / Map / Aura Type)
-- and summarize which dispel slots and native filter tokens it maps to.
local function classify_highlight_filter(self, filter_name, depth, out)
	reset_classify_out(out)
	if depth > MAX_CLASSIFY_DEPTH or not filter_name or filter_name == "" then
		out.impossible = true
		return
	end

	local filter = self:GetFilterDB(filter_name)
	if not filter then
		out.impossible = true
		return
	end

	local ftype = filter.filter_type
	if ftype == "False" then
		out.impossible = true
		return
	elseif ftype == "True" then
		return
	elseif ftype == "Buff" then
		if filter.buff then
			out.want_buff = true
			out.want_debuff = false
		else
			out.want_buff = false
			out.want_debuff = true
		end
		return
	elseif ftype == "Unit" then
		local op = filter.unit_operator
		if op == "friend" then
			out.want_friend = true
			out.want_enemy = false
		elseif op == "enemy" then
			out.want_friend = false
			out.want_enemy = true
		end
		return
	elseif ftype == "Name" then
		-- Name-list filters (such as !I / !J's *E / *D) cannot be expressed as
		-- dispel-type slots when auras are secret, and are empty by default.
		out.is_name_whitelist = true
		return
	elseif ftype == "Map" then
		local mapped
		if filter.map_type == "class" then
			mapped = filter.map and player_class and filter.map[player_class]
		elseif filter.map_type == "race" then
			mapped = filter.map and player_race and filter.map[player_race]
		end
		if not mapped or mapped == "" then
			out.impossible = true
			return
		end
		classify_highlight_filter(self, mapped, depth + 1, out)
		if filter_name == "&D" then
			out.player_dispel_only = true
		elseif filter_name == "&P" then
			out.player_purge_only = true
		end
		return
	elseif ftype == "Aura Type" then
		if filter.whitelist and type(filter.aura_type_list) == "table" then
			out.has_types = true
			for i = 1, #HIGHLIGHT_SLOTS do
				local token = HIGHLIGHT_SLOTS[i].token
				if filter.aura_type_list[token] then
					out.types[token] = true
				end
			end
		end
		return
	elseif ftype == "Meta" then
		local sub_filters = filter.filters
		local operators = filter.operators
		if type(sub_filters) ~= "table" or #sub_filters == 0 then
			out.impossible = true
			return
		end
		local sub_out = classify_scratch[depth + 1]
		classify_highlight_filter(self, sub_filters[1], depth + 1, out)
		for i = 2, #sub_filters do
			local op = operators and operators[i - 1] or "&"
			classify_highlight_filter(self, sub_filters[i], depth + 1, sub_out)
			if op == "|" then
				union_classify_out(out, sub_out)
			elseif op == "&" then
				intersect_classify_out(out, sub_out)
			end
		end
		return
	end
end

local function resolve_highlight_slot_plan(self, db, is_friend, plan)
	for i = 1, #HIGHLIGHT_SLOTS do
		local token = HIGHLIGHT_SLOTS[i].token
		local entry = plan[token]
		if not entry then
			entry = {}
			plan[token] = entry
		end
		entry.enabled = false
		entry.filter_str = nil
		entry.r = 1
		entry.g = 1
		entry.b = 1
	end

	local highlight_filters = db.highlight_filters
	if not highlight_filters or #highlight_filters == 0 then
		return false
	end

	local color_by_type_list = db.highlight_filters_color_by_type
	local custom_color_list = db.highlight_filters_custom_color
	local type_colors = self.db.profile.global.colors.type
	local shaman_poison_totem = has_shaman_poison_totem()
	local any_enabled = false
	local desc = classify_scratch[1]

	for id = 1, #highlight_filters do
		local filter_name = highlight_filters[id]
		if filter_name and filter_name ~= "" then
			classify_highlight_filter(self, filter_name, 1, desc)
			if not desc.impossible and not desc.is_name_whitelist then
				local unit_matches = (is_friend and desc.want_friend) or (not is_friend and desc.want_enemy)
				if unit_matches then
					local use_debuff = desc.want_debuff and (is_friend or not desc.want_buff)
					local use_buff = desc.want_buff and (not is_friend or not desc.want_debuff)
					if use_debuff or use_buff then
						local use_type_color = color_by_type_list and color_by_type_list[id]
						local custom_c = custom_color_list and custom_color_list[id]
						for i = 1, #HIGHLIGHT_SLOTS do
							local slot_def = HIGHLIGHT_SLOTS[i]
							local token = slot_def.token
							local entry = plan[token]
							if not entry.enabled then
								local token_allowed = false
								local filter_str
								if use_debuff and slot_def.is_debuff_type then
									if desc.player_dispel_only then
										-- Use Blizzard's native RAID_PLAYER_DISPELLABLE for
										-- player-dispellable debuffs; Shaman Poison Cleansing Totem
										-- is not covered by RAID_PLAYER_DISPELLABLE so Poison uses
										-- HARMFUL when that talent is known.
										token_allowed = true
										if token == "Poison" and shaman_poison_totem then
											filter_str = "HARMFUL"
										else
											filter_str = "HARMFUL|RAID_PLAYER_DISPELLABLE"
										end
									elseif not desc.has_types or desc.types[token] then
										token_allowed = true
										filter_str = "HARMFUL"
									end
								elseif use_buff and slot_def.is_buff_type then
									if not desc.has_types or desc.types[token] then
										token_allowed = true
										filter_str = "HELPFUL"
									end
								end

								if token_allowed and filter_str then
									entry.enabled = true
									entry.filter_str = filter_str
									local src_color
									if use_type_color then
										src_color = type_colors and (type_colors[token] or type_colors["nil"])
									else
										src_color = custom_c
									end
									entry.r = clamp_channel(src_color and src_color[1], 1)
									entry.g = clamp_channel(src_color and src_color[2], 1)
									entry.b = clamp_channel(src_color and src_color[3], 1)
									any_enabled = true
								end
							end
						end
					end
				end
			end
		end
	end

	return any_enabled
end

local function disable_button_mouse(button)
	if button.EnableMouse then
		pcall(button.EnableMouse, button, false)
	end
	if button.SetMouseMotionEnabled then
		pcall(button.SetMouseMotionEnabled, button, false)
	end
	if button.SetMouseClickEnabled then
		pcall(button.SetMouseClickEnabled, button, false)
	end
end

local function apply_highlight_button_style(button, bd, cd)
	local ok_all = true
	local frame_level = cd.frame_level
	if frame_level and bd.frame_level ~= frame_level then
		if pcall(button.SetFrameLevel, button, frame_level) then
			bd.frame_level = frame_level
		else
			ok_all = false
		end
	end

	local tex = bd.tex
	if not tex then
		return ok_all
	end

	local tex_path = cd.tex_path or HighlightBorder_path
	if bd.tex_path ~= tex_path then
		if pcall(tex.SetTexture, tex, tex_path) then
			bd.tex_path = tex_path
		else
			ok_all = false
		end
	end

	local entry = cd.slot_plan and cd.slot_plan[bd.token]
	local r = entry and entry.r or 1
	local g = entry and entry.g or 1
	local b = entry and entry.b or 1
	local color_fp = string_format("%.3f,%.3f,%.3f", r, g, b)
	if bd.color_fp ~= color_fp then
		if pcall(tex.SetVertexColor, tex, r, g, b) then
			bd.color_fp = color_fp
		else
			ok_all = false
		end
	end

	return ok_all
end

local function restyle_highlight_buttons(container, cd)
	if are_auras_secret() then
		cd.pending_restyle = true
		pending_highlight_restyle[container] = true
		return
	end

	local all_ok = true
	for button in pairs(cd.buttons) do
		local bd = highlight_button_data[button]
		if bd then
			if not apply_highlight_button_style(button, bd, cd) then
				all_ok = false
			end
		end
	end

	if all_ok then
		cd.pending_restyle = nil
		pending_highlight_restyle[container] = nil
	else
		cd.pending_restyle = true
		pending_highlight_restyle[container] = true
	end
end

-- Creates an initializeFrame callback for one add-only dispel highlight slot.
local function make_highlight_slot_initializer(container, slot_def, use_slots)
	return function(button)
		local cd = highlight_container_data[container]
		local frame = cd and cd.frame
		local bd = {
			token = slot_def.token,
			sublevel = slot_def.sublevel,
		}
		highlight_button_data[button] = bd

		if cd then
			cd.buttons[button] = true
		end

		pcall(button.SetSize, button, 1, 1)
		if use_slots and frame then
			pcall(button.ClearAllPoints, button)
			pcall(button.SetPoint, button, "CENTER", frame, "CENTER")
		end

		local tex = button:CreateTexture(nil, "OVERLAY", nil, slot_def.sublevel)
		if frame then
			tex:SetAllPoints(frame)
		else
			tex:SetAllPoints(button)
		end
		tex:SetBlendMode("ADD")
		tex:SetAlpha(0.75)
		bd.tex = tex

		if cd then
			apply_highlight_button_style(button, bd, cd)
		end

		-- Must run last so the highlight slot never blocks clicks or tooltips.
		disable_button_mouse(button)
	end
end

local function get_or_create_highlight_container(frame)
	local container = frame.aura_highlight_container
	if container then
		return container, highlight_container_data[container]
	end

	local ok, created = pcall(CreateFrame, "AuraContainer", nil, frame, "CustomAuraContainerTemplate")
	if not ok or not created then
		return nil, nil
	end

	created:SetPoint("CENTER", frame, "CENTER", 0, 0)
	created:SetSize(1, 1)
	disable_button_mouse(created)

	local cd = {
		frame = frame,
		unit = nil,
		use_slots = created.AddAuraSlot ~= nil,
		slots_added = false,
		buttons = setmetatable({}, { __mode = "k" }),
		slot_plan = {},
		slot_applied = {},
	}
	highlight_container_data[created] = cd
	active_highlight_containers[created] = true
	frame.aura_highlight_container = created

	return created, cd
end

local function hide_highlight_container(container)
	if not container then
		return
	end
	local cd = highlight_container_data[container]
	container:Hide()
	pcall(container.SetUnit, container, nil)
	if cd then
		cd.unit = nil
	end
end

function PitBull4_Aura:HideHighlightContainer(frame)
	if not frame then
		return
	end
	hide_highlight_container(frame.aura_highlight_container)
end

function PitBull4_Aura:MarkAllHighlightContainersDirtyStyle()
	for container in pairs(active_highlight_containers) do
		local cd = highlight_container_data[container]
		if cd then
			cd.force_restyle = true
		end
	end
end

function PitBull4_Aura:UpdateHighlightContainer(frame, db)
	local unit = frame and frame.unit
	if not frame or frame.force_show or not db or not db.enabled or not db.highlight or not unit then
		self:HideHighlightContainer(frame)
		return
	end

	local container, cd = get_or_create_highlight_container(frame)
	if not container or not cd then
		return
	end

	local is_friend = SafeBoolean(UnitIsFriend("player", unit), false)
	local any_enabled = resolve_highlight_slot_plan(self, db, is_friend, cd.slot_plan)
	if not any_enabled then
		hide_highlight_container(container)
		return
	end

	local frame_level = (frame.overlay and frame.overlay:GetFrameLevel()) or (frame:GetFrameLevel() + 17)
	local tex_path = get_highlight_texture_path(db.highlight_style)

	local prev_unit = cd.unit
	local unit_changed = (prev_unit ~= unit)
	cd.frame_level = frame_level
	cd.tex_path = tex_path
	cd.db = db
	if unit_changed then
		cd.unit = unit
	end

	if cd.container_frame_level ~= frame_level then
		container:SetFrameLevel(frame_level)
		cd.container_frame_level = frame_level
	end

	local use_slots = cd.use_slots
	local slot_cfg_changed = false

	if not cd.slots_added then
		for i = 1, #HIGHLIGHT_SLOTS do
			local slot_def = HIGHLIGHT_SLOTS[i]
			local token = slot_def.token
			local entry = cd.slot_plan[token]
			local enabled = entry and entry.enabled and true or false
			local filter_str = (entry and entry.filter_str) or (slot_def.is_debuff_type and "HARMFUL" or "HELPFUL")
			local cand = enabled and CANDIDATE_FILTERS[token] or NO_DISPEL_TYPES

			if use_slots then
				pcall(container.AddAuraSlot, container, slot_def.key, filter_str, {
					candidateFilters = cand,
					initializeFrame = make_highlight_slot_initializer(container, slot_def, true),
				})
				if not enabled and container.SetAuraSlotEnabled then
					pcall(container.SetAuraSlotEnabled, container, slot_def.key, false)
				end
			else
				pcall(container.AddAuraGroup, container, slot_def.key, filter_str, {
					maxFrameCount = enabled and 1 or 0,
					candidateFilters = cand,
					initializeFrame = make_highlight_slot_initializer(container, slot_def, false),
					layout = FALLBACK_GROUP_LAYOUT,
				})
				if not enabled and container.SetAuraGroupEnabled then
					pcall(container.SetAuraGroupEnabled, container, slot_def.key, false)
				end
			end

			local applied = cd.slot_applied[token]
			if not applied then
				applied = {}
				cd.slot_applied[token] = applied
			end
			applied.enabled = enabled
			applied.filter_str = filter_str
		end
		cd.slots_added = true
		slot_cfg_changed = true
	else
		for i = 1, #HIGHLIGHT_SLOTS do
			local slot_def = HIGHLIGHT_SLOTS[i]
			local token = slot_def.token
			local entry = cd.slot_plan[token]
			local enabled = entry and entry.enabled and true or false
			local filter_str = (entry and entry.filter_str) or (slot_def.is_debuff_type and "HARMFUL" or "HELPFUL")
			local applied = cd.slot_applied[token]

			if not applied or applied.filter_str ~= filter_str then
				if use_slots then
					if container.SetAuraSlotFilterString then
						pcall(container.SetAuraSlotFilterString, container, slot_def.key, filter_str)
					end
				else
					if container.SetAuraGroupFilterString then
						pcall(container.SetAuraGroupFilterString, container, slot_def.key, filter_str)
					end
				end
				if applied then
					applied.filter_str = filter_str
				end
				slot_cfg_changed = true
			end

			if not applied or applied.enabled ~= enabled then
				local cand = enabled and CANDIDATE_FILTERS[token] or NO_DISPEL_TYPES
				if use_slots then
					if container.SetAuraSlotEnabled then
						pcall(container.SetAuraSlotEnabled, container, slot_def.key, enabled)
					end
					if container.SetAuraSlotCandidateFilters then
						pcall(container.SetAuraSlotCandidateFilters, container, slot_def.key, cand)
					end
				else
					if enabled then
						if container.SetAuraGroupEnabled then
							pcall(container.SetAuraGroupEnabled, container, slot_def.key, true)
						end
						if container.SetAuraGroupMaxFrameCount then
							pcall(container.SetAuraGroupMaxFrameCount, container, slot_def.key, 1)
						end
					else
						if container.SetAuraGroupMaxFrameCount then
							pcall(container.SetAuraGroupMaxFrameCount, container, slot_def.key, 0)
						end
						if container.SetAuraGroupEnabled then
							pcall(container.SetAuraGroupEnabled, container, slot_def.key, false)
						end
					end
					if container.SetAuraGroupCandidateFilters then
						pcall(container.SetAuraGroupCandidateFilters, container, slot_def.key, cand)
					end
				end
				if applied then
					applied.enabled = enabled
				end
				slot_cfg_changed = true
			end
		end
	end

	-- Compute style fingerprint (texture path, frame level, and resolved slot colors).
	local m = cd.slot_plan.Magic
	local cu = cd.slot_plan.Curse
	local di = cd.slot_plan.Disease
	local po = cd.slot_plan.Poison
	local en = cd.slot_plan.Enrage
	local style_fp = string_format(
		"%s|%d|%.3f,%.3f,%.3f|%.3f,%.3f,%.3f|%.3f,%.3f,%.3f|%.3f,%.3f,%.3f|%.3f,%.3f,%.3f",
		tex_path, frame_level,
		m.r, m.g, m.b,
		cu.r, cu.g, cu.b,
		di.r, di.g, di.b,
		po.r, po.g, po.b,
		en.r, en.g, en.b
	)
	local needs_restyle = cd.pending_restyle
		or cd.force_restyle
		or (cd.style_fp ~= nil and cd.style_fp ~= style_fp)
	cd.style_fp = style_fp
	if needs_restyle then
		cd.force_restyle = nil
		restyle_highlight_buttons(container, cd)
	end

	local was_shown = container:IsShown()
	if unit_changed or not was_shown then
		pcall(container.SetUnit, container, unit)
		container:Show()
		pcall(container.UpdateAllAuras, container)
	elseif slot_cfg_changed then
		pcall(container.UpdateAllAuras, container)
	end
end

function PitBull4_Aura:RefreshHighlightContainersForUnit(target_unit)
	for container in pairs(active_highlight_containers) do
		local cd = highlight_container_data[container]
		if cd and cd.unit == target_unit and container:IsShown() then
			pcall(container.UpdateAllAuras, container)
		end
	end
end

function PitBull4_Aura:DrainDeferredHighlightRestyles()
	if are_auras_secret() then
		return
	end
	for container in pairs(pending_highlight_restyle) do
		local cd = highlight_container_data[container]
		if cd then
			restyle_highlight_buttons(container, cd)
		else
			pending_highlight_restyle[container] = nil
		end
	end
end

function PitBull4_Aura:OnHighlightSpellsChanged()
	if not self.UsesAuraContainer or not self:UsesAuraContainer() then
		return
	end
	for container in pairs(active_highlight_containers) do
		local cd = highlight_container_data[container]
		local frame = cd and cd.frame
		if frame and frame.unit and not frame.force_show then
			local db = self:GetLayoutDB(frame)
			if db and db.enabled and db.highlight then
				self:UpdateHighlightContainer(frame, db)
			end
		end
	end
end
