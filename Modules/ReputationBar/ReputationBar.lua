
local PitBull4 = _G.PitBull4
local L = PitBull4.L
local ExpansionAtLeast = PitBull4.Compat.ExpansionAtLeast
local Reputation = PitBull4.Compat.Reputation
local GetWatchedFactionInfo = Reputation.GetWatchedFactionInfo

local EXAMPLE_VALUE = 0.3
local FRIENDSHIP_REACTION_MAP = {
	[1] = 1, -- Hated (Red)
	[2] = 3, -- Hostile (Orange)
	[3] = 4, -- Neutral (Yellow)
	[4] = 5, -- Friendly (Green)
}

local PitBull4_ReputationBar = PitBull4:NewModule("ReputationBar")
local player_in_world = false

PitBull4_ReputationBar:SetModuleType("bar")
PitBull4_ReputationBar:SetName(L["Reputation bar"])
PitBull4_ReputationBar:SetDescription(L["Show a reputation bar."])
PitBull4_ReputationBar:SetDefaults({
	size = 1,
	position = 3,
})

function PitBull4_ReputationBar:OnEnable()
	-- Reputation updates belong to this module. Avoid hooking Blizzard's
	-- shared status-bar manager, which also handles XP and override bars.
	player_in_world = PitBull4.world_ready and not PitBull4.leaving_world or false
	self:RegisterEvent("PLAYER_ENTERING_WORLD")
	self:RegisterEvent("PLAYER_LEAVING_WORLD")
	self:RegisterEvent("UPDATE_FACTION", "UpdateReputation")
	PitBull4.Compat.RegisterOptionalEvent(self, "MAJOR_FACTION_RENOWN_LEVEL_CHANGED", "UpdateReputation")
	self:UpdateReputation()
end

function PitBull4_ReputationBar:OnDisable()
	player_in_world = false
end

function PitBull4_ReputationBar:UpdateReputation()
	if player_in_world and self:IsEnabled() then
		self:UpdateForUnitID("player")
	end
end

function PitBull4_ReputationBar:PLAYER_ENTERING_WORLD()
	player_in_world = true
	self:UpdateReputation()
end

function PitBull4_ReputationBar:PLAYER_LEAVING_WORLD()
	player_in_world = false
end

function PitBull4_ReputationBar:GetValue(frame)
	if frame.unit ~= "player" then
		return nil
	end

	local name, reaction, min, max, value, faction_id = GetWatchedFactionInfo()
	if not name or faction_id == 0 then
		return nil
	end

	if ExpansionAtLeast(LE_EXPANSION_LEGION or 6) and Reputation.IsFactionParagon and Reputation.IsFactionParagon(faction_id) then
		local paragon_value, threshold, _, has_reward = Reputation.GetFactionParagonInfo(faction_id)
		min, max = 0, threshold
		value = paragon_value % threshold
		if has_reward then
			value = value + threshold
		end
	elseif ExpansionAtLeast(LE_EXPANSION_DRAGONFLIGHT or 9) and Reputation.IsMajorFaction and Reputation.IsMajorFaction(faction_id) then
		local faction_info = Reputation.GetMajorFactionData and Reputation.GetMajorFactionData(faction_id)
		if faction_info then
			min, max = 0, faction_info.renownLevelThreshold
		end
	elseif ExpansionAtLeast(LE_EXPANSION_MISTS_OF_PANDARIA or 4) and Reputation.GetFriendshipReputation then
		local rep_info = Reputation.GetFriendshipReputation(faction_id)
		local friendship_id = rep_info and rep_info.friendshipFactionID or 0
		if friendship_id > 0 then
			if rep_info.nextThreshold then
				min, max, value = rep_info.reactionThreshold, rep_info.nextThreshold, rep_info.standing
			else -- max rank: show a full bar
				min, max, value = 0, 1, 1
			end
		elseif reaction == 8 then -- max rank: show a full bar
			min, max, value = 0, 1, 1
		end
	end

	-- Normalize values
	max = max - min
	value = value - min
	min = 0
	if max == 0 then
		return 0
	end
	return (value - min) / max
end
function PitBull4_ReputationBar:GetExampleValue(frame)
	if frame and frame.unit ~= "player" then
		return nil
	end
	return EXAMPLE_VALUE
end

function PitBull4_ReputationBar:GetColor(frame, value)
	local name, reaction, _, _, _, faction_id = GetWatchedFactionInfo()
	if not name or faction_id == 0 then
		return nil
	end

	if ExpansionAtLeast(LE_EXPANSION_LEGION or 6) and Reputation.IsFactionParagon and Reputation.IsFactionParagon(faction_id) then
		reaction = "paragon"
	elseif ExpansionAtLeast(LE_EXPANSION_MISTS_OF_PANDARIA or 4) and Reputation.GetFriendshipReputation then
		local rep_info = Reputation.GetFriendshipReputation(faction_id)
		if rep_info and rep_info.friendshipFactionID > 0 then
			-- span the distinct reaction colors across however many ranks
			local color_index = rep_info.overrideColor
			if not color_index and Reputation.GetFriendshipReputationRanks then
				local rank_info = Reputation.GetFriendshipReputationRanks(rep_info.friendshipFactionID)
				if rank_info then
					local num_colors = #FRIENDSHIP_REACTION_MAP
					if _G.NPCFriendshipStatusBarMixin and _G.NPCFriendshipStatusBarMixin.GetColorIndex then
						color_index = _G.NPCFriendshipStatusBarMixin:GetColorIndex(rank_info.currentLevel, rank_info.maxLevel, num_colors)
					else
						local max_level = math.max(1, rank_info.maxLevel or 1)
						local level = math.min(max_level, math.max(1, rank_info.currentLevel or 1))
						color_index = math.min(num_colors, math.max(1, math.floor((level / max_level) * num_colors + 0.5)))
					end
					if rep_info.reversedColor then
						color_index = (num_colors + 1) - color_index
					end
				end
			end
			if color_index then
				reaction = FRIENDSHIP_REACTION_MAP[color_index]
			end
		end
	end

	local color = PitBull4.ReactionColors[reaction]
	if color then
		return color[1], color[2], color[3]
	end
end
function PitBull4_ReputationBar:GetExampleColor(frame)
	local color = PitBull4.ReactionColors[5]
	return color[1], color[2], color[3]
end
