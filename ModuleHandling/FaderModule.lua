local _G = _G
local PitBull4 = _G.PitBull4

local DEBUG = PitBull4.DEBUG
local expect = PitBull4.expect
local IsValueAccessible = PitBull4.Compat.IsValueAccessible
local math_min = math.min

-- Constants -----------------------------------------------------------------
-- how long in seconds it would take to go from 100% to 0% opacity (or the other way around)
local FADE_TIME = 0.5

-- how many opacity points can change in one second
local OPACITY_POINTS_PER_SECOND = 1 / FADE_TIME
------------------------------------------------------------------------------

local FaderModule = PitBull4:NewModuleType("fader", {
	enabled = true,
})

-- a dictionary of module to a dictionary of frame to final opacity level
local module_to_frame_to_opacity = {}
local module_to_frame_to_priority = {}
local module_to_frame_to_secret_bool = {}
local module_to_frame_to_secret_opacity = {}

-- a set of frames that should be checked for opacity changes
local changing_frames = {}

local function get_frame_secret_opacity(frame)
	local active_bool
	local active_opacity
	for module, frame_to_opacity in pairs(module_to_frame_to_secret_opacity) do
		local out_opacity = frame_to_opacity[frame]
		if out_opacity ~= nil then
			if active_opacity == nil or out_opacity < active_opacity then
				active_opacity = out_opacity
				active_bool = module_to_frame_to_secret_bool[module][frame]
			end
		end
	end
	return active_bool, active_opacity
end

local function apply_secret_opacity(frame)
	if not frame.SetAlphaFromBoolean then
		return false
	end

	local secret_bool, secret_out_opacity = get_frame_secret_opacity(frame)
	if secret_out_opacity == nil then
		return false
	end

	local in_range_opacity = PitBull4:GetFinalFrameOpacity(frame)
	local out_of_range_opacity = math_min(in_range_opacity, secret_out_opacity)

	frame:SetAlphaFromBoolean(secret_bool, in_range_opacity, out_of_range_opacity)
	-- XXX Quick fix for model widgets not inheriting alpha https://github.com/Stanzilla/WoWUIBugs/issues/295
	if frame.Portrait and frame.Portrait.model and frame.Portrait.model.SetAlphaFromBoolean then
		frame.Portrait.model:SetAlphaFromBoolean(secret_bool, in_range_opacity, out_of_range_opacity)
	end

	changing_frames[frame] = nil
	return true
end

--- Return how opaque a frame will be once animation completes.
-- @param frame the Unit Frame to check.
-- @usage local opacity = PitBull4:GetFinalFrameOpacity(frame)
-- @return a number within [0, 1]
function PitBull4:GetFinalFrameOpacity(frame)
	if DEBUG then
		expect(frame, 'typeof', 'frame')
	end

	local layout_db = frame.layout_db
	local unit = frame.unit

	local low = layout_db and layout_db.opacity_max or 1
	local max_priority
	for module, frame_to_opacity in pairs(module_to_frame_to_opacity) do
		local frame_to_priority = module_to_frame_to_priority[module]
		local priority = frame_to_priority[frame]
		local opacity = frame_to_opacity[frame]
		if priority and (not max_priority or priority > max_priority) then
			low = layout_db and layout_db.opacity_max or 1
			max_priority = priority
		end
		if opacity and opacity < low and (not priority or not max_priority or priority >= max_priority) then
			low = opacity
		end
	end
	return low
end

local timerFrame = CreateFrame("Frame")
timerFrame:SetScript("OnUpdate", function(self, elapsed)
	local opacity_delta = elapsed * OPACITY_POINTS_PER_SECOND
	for frame in pairs(changing_frames) do
		if not frame:IsVisible() then
			changing_frames[frame] = nil
		elseif not apply_secret_opacity(frame) then
			local final_opacity = PitBull4:GetFinalFrameOpacity(frame)
			local current_opacity = frame:GetAlpha()

			if not IsValueAccessible(current_opacity) then
				frame:SetAlpha(final_opacity)
				-- XXX Quick fix for model widgets not inheriting alpha https://github.com/Stanzilla/WoWUIBugs/issues/295
				if frame.Portrait and frame.Portrait.model then
					frame.Portrait.model:SetAlpha(final_opacity)
				end
				changing_frames[frame] = nil
			elseif final_opacity ~= current_opacity then
				local result_opacity
				if not frame.layout_db.opacity_smooth then
					result_opacity = final_opacity
				elseif final_opacity < current_opacity then
					result_opacity = current_opacity - opacity_delta
					if result_opacity < final_opacity then
						result_opacity = final_opacity
					end
				else
					result_opacity = current_opacity + opacity_delta
					if result_opacity > final_opacity then
						result_opacity = final_opacity
					end
				end

				frame:SetAlpha(result_opacity)
				-- XXX Quick fix for model widgets not inheriting alpha https://github.com/Stanzilla/WoWUIBugs/issues/295
				if frame.Portrait and frame.Portrait.model then
					frame.Portrait.model:SetAlpha(result_opacity)
				end
				if result_opacity == final_opacity then
					changing_frames[frame] = nil
				end
			else
				changing_frames[frame] = nil
			end
		end
	end
	if not next(changing_frames) then
		timerFrame:Hide()
	end
end)
timerFrame:Hide()

function PitBull4:RecheckAllOpacities()
	local any_changing = false
	for frame in PitBull4:IterateFrames() do
		if not apply_secret_opacity(frame) then
			changing_frames[frame] = true
			any_changing = true
		end
	end
	if any_changing then
		timerFrame:Show()
	end
end

--- Handle the frame being hidden
-- @param frame the Unit Frame hidden.
-- @usage MyModule:OnHide(frame)
function FaderModule:OnHide(frame)
	if DEBUG then
		expect(frame, 'typeof', 'frame')
	end

	-- No point in removing the opacity change, it'll be set anyway
	-- when the frame is shown.
	return
end

--- Remove any opacity value for this module.
-- @param frame the Unit Frame to clear
-- @usage MyModule:ClearFrame(frame)
-- @return false, since :UpdateLayout isn't required for this type of module
function FaderModule:ClearFrame(frame)
	if DEBUG then
		expect(frame, 'typeof', 'frame')
	end

	local frame_to_opacity = module_to_frame_to_opacity[self]
	local frame_to_priority = module_to_frame_to_priority[self]
	local frame_to_secret_bool = module_to_frame_to_secret_bool[self]
	local frame_to_secret_opacity = module_to_frame_to_secret_opacity[self]
	if not frame_to_opacity and not frame_to_priority and not frame_to_secret_opacity then
		return false
	end

	local update = false

	if frame_to_opacity and frame_to_opacity[frame] then
		frame_to_opacity[frame] = nil
		update = true
	end

	if frame_to_priority and frame_to_priority[frame] then
		frame_to_priority[frame] = nil
		update = true
	end

	if frame_to_secret_opacity and frame_to_secret_opacity[frame] ~= nil then
		frame_to_secret_opacity[frame] = nil
		if frame_to_secret_bool then
			frame_to_secret_bool[frame] = nil
		end
		update = true
	end

	if update then
		if not apply_secret_opacity(frame) then
			changing_frames[frame] = true
			timerFrame:Show()
		end
	end

	return false
end

--- Call the :GetOpacity function on the fader module regarding the given frame.
-- The lowest opacity from the highest priority module will be used on the frame.
-- @param the module
-- @param frame the frame to get the opacity of
-- @usage local opacity, priority = call_opacity_function(MyModule, someFrame)
-- @return opacity nil or a number within [0, 1]
-- @return priority nil (treated as zero) or a number
local function call_opacity_function(self, frame)
	if not self.GetOpacity then
		return nil, nil
	end

	local layout_db = frame.layout_db

	local opacity_min = layout_db.opacity_min
	local opacity_max = layout_db.opacity_max

	local value, priority
	-- Extra frame.unit test here is a workaround for the same root issue
	-- as we have in BarModules.  See ticket 475.
	if PitBull4.Utils.FrameHasUnit(frame) and frame.unit then
		value, priority = self:GetOpacity(frame)
	end
	if not value or value >= opacity_max or value ~= value then
		return opacity_max, priority
	elseif value < opacity_min then
		return opacity_min, priority
	else
		return value, priority
	end
end

local function call_secret_opacity_function(self, frame)
	if not self.GetSecretOpacity then
		return nil, nil
	end

	local layout_db = frame.layout_db
	local opacity_min = layout_db and layout_db.opacity_min or 0
	local opacity_max = layout_db and layout_db.opacity_max or 1

	local secret_bool, out_opacity
	if PitBull4.Utils.FrameHasUnit(frame) and frame.unit then
		secret_bool, out_opacity = self:GetSecretOpacity(frame)
	end
	if out_opacity == nil or not IsValueAccessible(out_opacity) or type(out_opacity) ~= "number" then
		return nil, nil
	end
	if IsValueAccessible(secret_bool) and secret_bool == nil then
		return nil, nil
	end
	if out_opacity ~= out_opacity or out_opacity >= opacity_max then
		out_opacity = opacity_max
	elseif out_opacity < opacity_min then
		out_opacity = opacity_min
	end
	return secret_bool, out_opacity
end

--- Update the opacity value for the current module
-- @param frame the Unit Frame to update
-- @usage MyModule:UpdateStatusBar(frame)
-- @return false, since :UpdateLayout isn't required for this type of module
function FaderModule:UpdateFrame(frame)
	if DEBUG then
		expect(frame, 'typeof', 'frame')
	end

	local frame_to_opacity = module_to_frame_to_opacity[self]
	if not frame_to_opacity then
		frame_to_opacity = {}
		module_to_frame_to_opacity[self] = frame_to_opacity
	end
	local frame_to_priority = module_to_frame_to_priority[self]
	if not frame_to_priority then
		frame_to_priority = {}
		module_to_frame_to_priority[self] = frame_to_priority
	end

	local opacity, priority = call_opacity_function(self, frame)
	if not opacity then
		return self:ClearFrame(frame)
	end
	if not priority then
		priority = 0
	end

	local changed = false
	if frame_to_opacity[frame] ~= opacity or frame_to_priority[frame] ~= priority then
		frame_to_opacity[frame] = opacity
		frame_to_priority[frame] = priority
		changed = true
	end

	local frame_to_secret_bool = module_to_frame_to_secret_bool[self]
	local frame_to_secret_opacity = module_to_frame_to_secret_opacity[self]
	local secret_bool, secret_out_opacity = call_secret_opacity_function(self, frame)
	if secret_out_opacity ~= nil then
		if not frame_to_secret_bool then
			frame_to_secret_bool = {}
			module_to_frame_to_secret_bool[self] = frame_to_secret_bool
		end
		if not frame_to_secret_opacity then
			frame_to_secret_opacity = {}
			module_to_frame_to_secret_opacity[self] = frame_to_secret_opacity
		end
		frame_to_secret_bool[frame] = secret_bool
		frame_to_secret_opacity[frame] = secret_out_opacity
		changed = true
	elseif frame_to_secret_opacity and frame_to_secret_opacity[frame] ~= nil then
		frame_to_secret_bool[frame] = nil
		frame_to_secret_opacity[frame] = nil
		changed = true
	end

	if changed then
		if not apply_secret_opacity(frame) then
			changing_frames[frame] = true
			timerFrame:Show()
		end
	end

	return false
end
