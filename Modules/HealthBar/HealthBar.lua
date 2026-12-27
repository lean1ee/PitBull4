local PitBull4 = _G.PitBull4
local L = PitBull4.L
local IsValueAccessible = PitBull4.Compat.IsValueAccessible
local SafeBoolean = PitBull4.Utils.SafeBoolean
local SafeNumber = PitBull4.Utils.SafeNumber

local EXAMPLE_VALUE = 0.8
local LIVE_FALLBACK_VALUE = 1
local STATE_FALLBACK_CURRENT = 1
local STATE_FALLBACK_MAXIMUM = 1

local C_CurveUtil = _G.C_CurveUtil
local CreateColor = _G.CreateColor
local CreateFrame = _G.CreateFrame
local Enum = _G.Enum
local UnitHealth = _G.UnitHealth
local UnitHealthMax = _G.UnitHealthMax
local UnitHealthPercent = _G.UnitHealthPercent
local UnitIsConnected = _G.UnitIsConnected
local UnitIsDeadOrGhost = _G.UnitIsDeadOrGhost
local UnitIsTapDenied = _G.UnitIsTapDenied
local next = _G.next
local pcall = _G.pcall
local securecallfunction = _G.securecallfunction
local type = _G.type
local unpack = _G.unpack or table.unpack
local wipe = _G.wipe or table.wipe

local PitBull4_HealthBar = PitBull4:NewModule("HealthBar")

PitBull4_HealthBar:SetModuleType("bar")
PitBull4_HealthBar:SetName(L["Health bar"])
PitBull4_HealthBar:SetDescription(L["Show a bar indicating the unit's health."])
PitBull4_HealthBar.allow_animations = true
PitBull4_HealthBar:SetDefaults({
    position = 1,
    color_by_class = true,
    hostility_color = true,
    hostility_color_npcs = true,
}, {
    colors = {
        dead = { 0.6, 0.6, 0.6 },
        disconnected = { 0.7, 0.7, 0.7 },
        tapped = { 0.5, 0.5, 0.5 },
        max_health = { 0, 1, 0 },
        half_health = { 1, 1, 0 },
        min_health = { 1, 0, 0 },
    }
})

local timerFrame = CreateFrame("Frame")
timerFrame:Hide()

local units_to_update = {}
local health_color_curve

local function invalidate_health_color_curve()
    health_color_curve = nil
end

local function get_health_color_curve(self)
    if health_color_curve then
        return health_color_curve
    end

    if not (C_CurveUtil and C_CurveUtil.CreateColorCurve and CreateColor) then
        return nil
    end

    local colors = self.db.profile.global.colors
    local min_health = colors.min_health
    local half_health = colors.half_health
    local max_health = colors.max_health
    if not (min_health and half_health and max_health) then
        return nil
    end

    local curve = C_CurveUtil.CreateColorCurve()
    if Enum and Enum.LuaCurveType and Enum.LuaCurveType.Linear then
        curve:SetType(Enum.LuaCurveType.Linear)
    end
    curve:AddPoint(0, CreateColor(min_health[1], min_health[2], min_health[3], 1))
    curve:AddPoint(0.5, CreateColor(half_health[1], half_health[2], half_health[3], 1))
    curve:AddPoint(1, CreateColor(max_health[1], max_health[2], max_health[3], 1))

    health_color_curve = curve
    return curve
end

local function read_health_curve_color(unit, curve)
    local color = UnitHealthPercent(unit, true, curve)
    if type(color) == "table" and type(color.GetRGB) == "function" then
        return color:GetRGB()
    end

    return nil
end

local function evaluate_health_color_curve(self, unit)
    if not unit or type(UnitHealthPercent) ~= "function" then
        return nil
    end

    local curve = get_health_color_curve(self)
    if not curve then
        return nil
    end

    if securecallfunction then
        return securecallfunction(read_health_curve_color, unit, curve)
    end

    local ok, r, g, b = pcall(read_health_curve_color, unit, curve)
    if ok then
        return r, g, b
    end

    return nil
end

local function call_unit_boolean(unit, func, default)
    if not unit or type(func) ~= "function" then
        return default
    end

    if securecallfunction then
        return SafeBoolean(securecallfunction(func, unit), default)
    end

    local ok, result = pcall(func, unit)
    if not ok then
        return default
    end

    return SafeBoolean(result, default)
end

local function is_unit_dead_or_ghost(unit)
    return call_unit_boolean(unit, UnitIsDeadOrGhost, false)
end

local function is_unit_connected(unit)
    return call_unit_boolean(unit, UnitIsConnected, true)
end

local function is_unit_tap_denied(unit)
    return call_unit_boolean(unit, UnitIsTapDenied, false)
end

local function clamp_zero_to_one(value)
    local numeric = SafeNumber(value)
    if numeric == nil or numeric ~= numeric then
        return nil
    end

    if numeric < 0 then
        return 0
    elseif numeric > 1 then
        return 1
    end

    return numeric
end

local function normalize_percent_value(raw_percent)
    local numeric = SafeNumber(raw_percent)
    if numeric == nil then
        return nil
    end

    return clamp_zero_to_one(numeric)
end

local function normalize_ratio_value(raw_current, raw_maximum)
    local current = SafeNumber(raw_current)
    local maximum = SafeNumber(raw_maximum)
    if current == nil or maximum == nil or maximum <= 0 then
        return nil
    end

    return clamp_zero_to_one(current / maximum)
end

local function read_normalized_health_percent(unit)
    return normalize_percent_value(UnitHealthPercent(unit, false))
end

local function read_normalized_health_ratio(unit)
    return normalize_ratio_value(UnitHealth(unit), UnitHealthMax(unit))
end

local function get_normalized_health_percent(unit)
    if type(UnitHealthPercent) ~= "function" then
        return nil
    end

    if securecallfunction then
        return securecallfunction(read_normalized_health_percent, unit)
    end

    local ok, normalized = pcall(read_normalized_health_percent, unit)
    if ok then
        return normalized
    end

    return nil
end

local function get_normalized_health_ratio(unit)
    if securecallfunction then
        return securecallfunction(read_normalized_health_ratio, unit)
    end

    local ok, normalized = pcall(read_normalized_health_ratio, unit)
    if ok then
        return normalized
    end

    return nil
end

local function queue_unit_update(unit)
    if not unit then
        return
    end

    units_to_update[unit] = true
    timerFrame:Show()
end

function PitBull4_HealthBar:OnEnable()
    invalidate_health_color_curve()
    self:RegisterEvent("UNIT_HEALTH")
    if not PitBull4.wow_retail then
        PitBull4.Compat.RegisterOptionalEvent(self, "UNIT_HEALTH_FREQUENT", "UNIT_HEALTH")
    end
    self:RegisterEvent("UNIT_MAXHEALTH", "UNIT_HEALTH")
    self:RegisterEvent("UNIT_CONNECTION", "UNIT_HEALTH")
    self:RegisterEvent("UNIT_FLAGS", "UNIT_HEALTH")
    self:RegisterEvent("PLAYER_ALIVE", "PLAYER_STATE_CHANGED")
    self:RegisterEvent("PLAYER_DEAD", "PLAYER_STATE_CHANGED")
    self:RegisterEvent("PLAYER_UNGHOST", "PLAYER_STATE_CHANGED")
    self:RegisterEvent("PLAYER_ENTERING_WORLD", "PLAYER_STATE_CHANGED")

    self:UpdateAll()
end

function PitBull4_HealthBar:OnProfileChanged()
    invalidate_health_color_curve()
end

function PitBull4_HealthBar:OnDisable()
    timerFrame:Hide()
    wipe(units_to_update)
end

timerFrame:SetScript("OnUpdate", function(self)
    self:Hide()

    if not next(units_to_update) then
        return
    end

    for frame in PitBull4:IterateFrames() do
        local unit = frame.best_unit or frame.unit
        if unit and units_to_update[unit] then
            PitBull4_HealthBar:Update(frame)
        end
    end

    wipe(units_to_update)
end)

local function get_health_value(unit)
    if not unit then
        return nil
    end

    if is_unit_dead_or_ghost(unit) then
        return LIVE_FALLBACK_VALUE
    end

    local normalized = get_normalized_health_percent(unit)
    if normalized ~= nil then
        return normalized
    end

    normalized = get_normalized_health_ratio(unit)
    if normalized ~= nil then
        return normalized
    end

    return nil
end

function PitBull4_HealthBar:GetValue(frame)
    local unit = frame.best_unit or frame.unit

    if PitBull4:IsInConfigMode() then
        return EXAMPLE_VALUE
    end

    -- Death, ghost, and connection state remain readable while numeric unit
    -- data is restricted. Resolve them first so the shared bar handler never
    -- interprets a valid non-live state as a request to delete the control.
    if unit and (not is_unit_connected(unit) or is_unit_dead_or_ghost(unit)) then
        return LIVE_FALLBACK_VALUE
    end

    if PitBull4.HasRestrictedUnitData and PitBull4:HasRestrictedUnitData() then
        if frame.force_show then
            return EXAMPLE_VALUE
        end

        return nil
    end

    return get_health_value(unit)
end

function PitBull4_HealthBar:GetRawValue(frame)
    local unit = frame.best_unit or frame.unit
    if not unit then
        return nil, nil
    end

    -- Keep the native StatusBar instance through non-live states. Plain 1/1
    -- values avoid secret-number arithmetic and let GetColor apply the user's
    -- dead or disconnected color without switching to BetterStatusBar.
    if not is_unit_connected(unit) or is_unit_dead_or_ghost(unit) then
        return STATE_FALLBACK_CURRENT, STATE_FALLBACK_MAXIMUM
    end

    return UnitHealth(unit), UnitHealthMax(unit)
end

function PitBull4_HealthBar:GetNativeValue(frame, deficit)
    local unit = frame.best_unit or frame.unit
    local curve = deficit and PitBull4.Compat.GetReverseCurve() or nil
    if unit and UnitHealthPercent and (not deficit or curve) then
        return UnitHealthPercent(unit, false, curve)
    end
end

function PitBull4_HealthBar:GetExampleValue()
    return EXAMPLE_VALUE
end

function PitBull4_HealthBar:GetColor(frame, value)
    if PitBull4:IsInConfigMode() then
        return self:GetExampleColor(frame, value)
    end

    local unit = frame.best_unit or frame.unit
    local colors = self.db.profile.global.colors

    if not unit or not is_unit_connected(unit) then
        local color = colors.disconnected
        return color[1], color[2], color[3], nil, true
    elseif is_unit_dead_or_ghost(unit) then
        local color = colors.dead
        return color[1], color[2], color[3], nil, true
    elseif is_unit_tap_denied(unit) then
        local color = colors.tapped
        return color[1], color[2], color[3], nil, true
    end

    if (PitBull4.HasRestrictedUnitData and PitBull4:HasRestrictedUnitData()) or not IsValueAccessible(value) then
        local r, g, b = evaluate_health_color_curve(self, unit)
        if type(r) == "number" and type(g) == "number" and type(b) == "number" then
            return r, g, b
        end
        return self:GetExampleColor(frame, value)
    end

    local normalized = clamp_zero_to_one(value)
    if normalized == nil then
        local r, g, b = evaluate_health_color_curve(self, unit)
        if type(r) == "number" and type(g) == "number" and type(b) == "number" then
            return r, g, b
        end
        return self:GetExampleColor(frame)
    end

    local high_r, high_g, high_b
    local low_r, low_g, low_b
    local gradient_value

    if normalized < 0.5 then
        high_r, high_g, high_b = unpack(colors.half_health)
        low_r, low_g, low_b = unpack(colors.min_health)
        gradient_value = normalized * 2
    else
        high_r, high_g, high_b = unpack(colors.max_health)
        low_r, low_g, low_b = unpack(colors.half_health)
        gradient_value = normalized * 2 - 1
    end

    local inverse_value = 1 - gradient_value

    return
        low_r * inverse_value + high_r * gradient_value,
        low_g * inverse_value + high_g * gradient_value,
        low_b * inverse_value + high_b * gradient_value
end

function PitBull4_HealthBar:GetExampleColor()
    return unpack(self.db.profile.global.colors.disconnected)
end

function PitBull4_HealthBar:UNIT_HEALTH(_, unit)
    if not unit then
        return
    end

    self:UpdateForUnitID(unit)
    queue_unit_update(unit)
end

function PitBull4_HealthBar:PLAYER_STATE_CHANGED()
    self:UpdateForUnitID("player")
    queue_unit_update("player")
end

PitBull4_HealthBar:SetColorOptionsFunction(function(self)
    local function get(info)
        return unpack(self.db.profile.global.colors[info[#info]])
    end

    local function set(info, r, g, b)
        local key = info[#info]
        local color = self.db.profile.global.colors[key]
        color[1], color[2], color[3] = r, g, b
        if key == "min_health" or key == "half_health" or key == "max_health" then
            invalidate_health_color_curve()
        end
    end

    return "dead", {
        type = "color",
        name = L["Dead"],
        get = get,
        set = set,
    },
    "disconnected", {
        type = "color",
        name = L["Disconnected"],
        get = get,
        set = set,
    },
    "tapped", {
        type = "color",
        name = L["Tapped"],
        get = get,
        set = set,
    },
    "max_health", {
        type = "color",
        name = L["Full health"],
        get = get,
        set = set,
    },
    "half_health", {
        type = "color",
        name = L["Half health"],
        get = get,
        set = set,
    },
    "min_health", {
        type = "color",
        name = L["Empty health"],
        get = get,
        set = set,
    },
    function()
        local color = self.db.profile.global.colors.dead
        color[1], color[2], color[3] = 0.6, 0.6, 0.6

        color = self.db.profile.global.colors.disconnected
        color[1], color[2], color[3] = 0.7, 0.7, 0.7

        color = self.db.profile.global.colors.tapped
        color[1], color[2], color[3] = 0.5, 0.5, 0.5

        color = self.db.profile.global.colors.max_health
        color[1], color[2], color[3] = 0, 1, 0

        color = self.db.profile.global.colors.half_health
        color[1], color[2], color[3] = 1, 1, 0

        color = self.db.profile.global.colors.min_health
        color[1], color[2], color[3] = 1, 0, 0

        invalidate_health_color_curve()
    end
end)
