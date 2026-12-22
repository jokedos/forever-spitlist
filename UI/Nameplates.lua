-- Spitlist: marks spitlisted players' nameplates with a pulsing spit icon.
--
-- Limits set by the client, not by us:
--   * Friendly nameplates inside instances are "forbidden" frames: no addon may touch them.
--   * Unit names can be secret (combat/PvP restrictions): those plates are skipped.
--   * Friendly nameplates only exist if the player has them enabled (Shift+V).
-- We never modify Blizzard's nameplate (no recoloring, no reparenting): we only attach
-- our own child frame, which keeps the nameplates taint-free.

local _, ns = ...
local Util, Data, L, Theme = ns.Util, ns.Data, ns.L, ns.Theme

local Nameplates = {}
ns.Nameplates = Nameplates

local ICON_SIZE = 26
local markers = setmetatable({}, { __mode = "k" }) -- [plate] = our marker frame (weak keys)
local unitPlates = {}                                 -- [unit token] = plate

local function createMarker(plate)
    local m = CreateFrame("Frame", nil, plate)
    m:SetSize(ICON_SIZE, ICON_SIZE)
    m:SetPoint("BOTTOM", plate, "TOP", 0, 2)
    m:SetFrameStrata("HIGH")
    m:EnableMouse(false) -- never steal clicks meant for the nameplate

    local ring = Theme.RoundIcon(m, Theme.WHITE, ICON_SIZE, "ARTWORK")
    ring:SetPoint("CENTER")
    ring:SetVertexColor(Theme.RGB("tongue"))
    local icon = Theme.RoundIcon(m, Theme.ICON_SPIT, ICON_SIZE - 4, "OVERLAY")
    icon:SetPoint("CENTER")

    local tag = Theme.Text(m, "GameFontNormalSmall", "tongue")
    tag:SetPoint("BOTTOM", m, "TOP", 0, 1)
    tag:SetText(L["SPIT"])
    local font, size = tag:GetFont()
    if font then tag:SetFont(font, (size or 10), "OUTLINE") end

    -- gentle pulse so it catches the eye in a crowd
    local pulse = m:CreateAnimationGroup()
    pulse:SetLooping("BOUNCE")
    local fade = pulse:CreateAnimation("Alpha")
    fade:SetFromAlpha(1)
    fade:SetToAlpha(0.45)
    fade:SetDuration(0.8)
    fade:SetSmoothing("IN_OUT")
    m.pulse = pulse

    m:Hide()
    return m
end

local function plateFor(unit)
    if not C_NamePlate or not C_NamePlate.GetNamePlateForUnit then return nil end
    local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
    if not ok or not plate then return nil end
    if plate.IsForbidden and plate:IsForbidden() then return nil end
    return plate
end

local function listedEntry(unit)
    if not Data.store or not ns:Settings().nameplateMarker then return nil end
    if ns.SafeBool(UnitIsPlayer(unit)) == false then return nil end -- secret = unknown: name decides
    local name, realm = UnitName(unit)
    name, realm = ns.SafeString(name), ns.SafeString(realm)
    if not name then return nil end
    realm = Util.NormalizeRealm(realm) or ns:GetPlayerRealm()
    return realm and Data:IsListed(name, realm)
end

local function hideMarker(plate)
    local m = plate and markers[plate]
    if m then
        m.pulse:Stop()
        m:Hide()
    end
end

local function update(unit)
    local plate = plateFor(unit)
    if not plate then return end
    unitPlates[unit] = plate
    local entry = listedEntry(unit)
    if not entry then return hideMarker(plate) end
    local m = markers[plate]
    if not m then
        m = createMarker(plate)
        markers[plate] = m
    end
    m:Show()
    if not m.pulse:IsPlaying() then m.pulse:Play() end
end

function Nameplates:UpdateAll()
    for unit, plate in pairs(unitPlates) do
        hideMarker(plate)
        update(unit)
    end
end

function Nameplates:Init()
    ns:RegisterEvent("NAME_PLATE_UNIT_ADDED", function(_, unit)
        if ns.SafeString(unit) then update(unit) end
    end)
    ns:RegisterEvent("NAME_PLATE_UNIT_REMOVED", function(_, unit)
        unit = ns.SafeString(unit)
        if not unit then return end
        hideMarker(unitPlates[unit])
        unitPlates[unit] = nil
    end)
    -- names of players you haven't seen yet arrive a moment after the plate appears
    ns:RegisterEvent("UNIT_NAME_UPDATE", function(_, unit)
        unit = ns.SafeString(unit)
        if unit and unitPlates[unit] then update(unit) end
    end)
    ns:On("ENTRIES_CHANGED", function() Nameplates:UpdateAll() end)
    ns:On("STORE_READY", function() Nameplates:UpdateAll() end)
    ns:On("SETTINGS_CHANGED", function() Nameplates:UpdateAll() end)
end
