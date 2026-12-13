local colors = {
    Outside = {0.28, 0.93, 0.61},
    Near = {1, 0.73, 0.26},
    Inside = {1, 0.30, 0.34},
    Unknown = {0.73, 0.78, 0.85},
}
local function Plain(value)
    if issecretvalue and issecretvalue(value) then return nil end
    return value
end

local function EstimateRadius(playerLevel, targetLevel)
    if not playerLevel or not targetLevel or playerLevel < 1 or targetLevel < 1 then return nil end
    local delta = targetLevel - playerLevel
    return math.max(5, math.min(45, 20 + delta))
end

local function Classify(radius, lower, upper)
    if not radius then return "Unknown" end
    if upper and upper <= radius - 3 then return "Inside" end
    if lower and lower >= radius + 3 then return "Outside" end
    if lower or upper then return "Near" end
    return "Unknown"
end

local function Number(value)
    value = Plain(value)
    if type(value) == "number" then return value end
end

local function Position(unit)
    if not UnitPosition then return end
    local ok, x, y, z, instance = pcall(UnitPosition, unit)
    if ok then return Number(x), Number(y), Number(z), Number(instance) end
end

local function DistanceText(unit, lower, upper)
    local px, py, pz, playerInstance = Position("player")
    local tx, ty, tz, targetInstance = Position(unit)
    if px and py and pz and tx and ty and tz and playerInstance
        and playerInstance == targetInstance then
        local dx, dy, dz = tx - px, ty - py, tz - pz
        return ("%.1f yd away"):format(math.sqrt(dx * dx + dy * dy + dz * dz))
    end
    if lower and upper then return ("%g–%g yd away"):format(lower, upper) end
    if upper then return ("≤%g yd away"):format(upper) end
    if lower then return (">%g yd away"):format(lower) end
    if UnitIsInInteractRange then
        local ok, inRange = pcall(UnitIsInInteractRange, unit)
        if ok and Plain(inRange) == true then return "In interact range" end
    end
    return "Distance unknown"
end

local function PullRadius(unit)
    if IsStealthed and Plain(IsStealthed()) ~= false then return nil end
    return EstimateRadius(Number(UnitLevel("player")), Number(UnitLevel(unit)))
end

local function CheckRange(library, unit, checkVisible, noItems)
    local ok, lower, upper = pcall(library.GetRange, library, unit, checkVisible, noItems)
    if ok then return Number(lower), Number(upper) end
end

local function RangeBounds(unit, selected)
    local library = LibStub:GetLibrary("PullRange-LibRangeCheck-3.0", true)
    if not library then return end

    local lower, upper = CheckRange(library, unit, true, false)
    if lower or upper then return lower, upper end

    -- Visible nameplates and mouseover tooltips already establish visibility.
    -- Retry with the non-item checks when an item probe cannot return a range.
    local rangeUnit = selected and "target" or unit
    return CheckRange(library, rangeUnit, false, true)
end

local active, pool = {}, {}
local function NewIndicator()
    local frame = CreateFrame("Frame", nil, UIParent)
    frame:SetSize(1, 1)
    frame:SetFrameStrata("MEDIUM")
    frame:EnableMouse(false)
    frame:Hide()
    local label = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetPoint("BOTTOM", frame, "TOP")
    label:SetShadowColor(0, 0, 0, 1)
    label:SetShadowOffset(1, -1)
    frame.label = label
    return frame
end

local function UpdateIndicator(unit, frame)
    local reaction = Plain(UnitReaction(unit, "player"))
    local selected = Plain(UnitIsUnit(unit, "target")) == true
    local unengaged = Plain(UnitAffectingCombat(unit)) == false
    if not Plain(UnitExists(unit))
        or Plain(UnitIsPlayer(unit)) ~= false
        or Plain(UnitIsDeadOrGhost(unit)) ~= false
        or (not selected and not unengaged)
        or (reaction ~= 1 and reaction ~= 2 and reaction ~= 3) then
        frame:Hide()
        frame.plate = nil
        return
    end

    local plate = C_NamePlate.GetNamePlateForUnit(unit)
    if not plate or not plate:IsVisible() then
        frame:Hide()
        frame.plate = nil
        return
    end
    if plate ~= frame.plate then
        frame:ClearAllPoints()
        frame:SetPoint("BOTTOM", plate, "TOP", 0, 20)
        frame.plate = plate
    end

    local radius = PullRadius(unit)
    local lower, upper
    if (unengaged and radius) or selected then
        lower, upper = RangeBounds(unit, selected)
    end

    local state = unengaged and Classify(radius, lower, upper) or "Unknown"
    local label = radius and ("~%d yd pull"):format(radius) or "Pull range unknown"
    if state ~= "Unknown" then label = state .. " " .. label end
    if selected then
        local distance = DistanceText(unit, lower, upper)
        label = unengaged and (distance .. " - " .. label) or distance
    end
    frame.label:SetTextColor(unpack(colors[state]))
    frame.label:SetText(label)
    frame:Show()
end

local function Track(unit)
    if unit and not active[unit] then
        active[unit] = table.remove(pool) or NewIndicator()
    end
end

local function Untrack(unit)
    local frame = active[unit]
    if frame then
        active[unit] = nil
        frame:Hide()
        frame:ClearAllPoints()
        frame.plate = nil
        pool[#pool + 1] = frame
    end
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("NAME_PLATE_UNIT_ADDED")
events:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
events:SetScript("OnEvent", function(_, event, unit)
    if event == "NAME_PLATE_UNIT_ADDED" then
        Track(unit)
    elseif event == "NAME_PLATE_UNIT_REMOVED" then
        Untrack(unit)
    else
        for tracked in pairs(active) do Untrack(tracked) end
        for _, plate in ipairs(C_NamePlate.GetNamePlates()) do
            Track(plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit))
        end
    end
end)
C_Timer.NewTicker(0.2, function()
    for unit, frame in pairs(active) do UpdateIndicator(unit, frame) end
end)

local function AddMouseoverDistance(tooltip)
    if tooltip ~= GameTooltip then return end
    local _, displayedUnit = tooltip:GetUnit()
    displayedUnit = Plain(displayedUnit)
    local unit = "mouseover"
    if type(displayedUnit) ~= "string"
        or Plain(UnitIsUnit(displayedUnit, unit)) ~= true
        or Plain(UnitIsPlayer(unit)) ~= false
        or Plain(UnitIsDeadOrGhost(unit)) ~= false then return end

    local lower, upper = RangeBounds(unit)
    local distance = DistanceText(unit, lower, upper)
    local reaction = Plain(UnitReaction(unit, "player"))
    local hostile = reaction == 1 or reaction == 2 or reaction == 3
    if hostile and Plain(UnitAffectingCombat(unit)) == false then
        local radius = PullRadius(unit)
        local state = Classify(radius, lower, upper)
        local pull = radius and ("~%d yd pull"):format(radius) or "Pull range unknown"
        local r, g, b = unpack(colors[state])
        tooltip:AddLine(distance .. "  ·  " .. pull, r, g, b)
    else
        tooltip:AddLine(distance, 0.73, 0.78, 0.85)
    end
end

if TooltipDataProcessor and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Unit then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, AddMouseoverDistance)
elseif GameTooltip and GameTooltip:HasScript("OnTooltipSetUnit") then
    GameTooltip:HookScript("OnTooltipSetUnit", AddMouseoverDistance)
end
