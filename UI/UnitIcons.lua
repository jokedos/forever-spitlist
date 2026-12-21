-- Spitlist: a small marker on the target and focus portraits while a listed player is shown.
-- Our icon frames are children of Blizzard's unit frames but never modify them,
-- so this stays taint-free (we only Show/Hide our own frames).

local _, ns = ...
local Util, Data, L = ns.Util, ns.Data, ns.L

local UnitIcons = {}
ns.UnitIcons = UnitIcons

local ICON = "Interface\\Icons\\Spell_Nature_Acid_01"
local icons = {} -- [unit] = frame

local function portraitOf(unitFrame)
    local container = unitFrame.TargetFrameContainer
    return (container and container.Portrait) or unitFrame.portrait or unitFrame
end

local function createIcon(unitFrame, unit)
    local f = CreateFrame("Frame", nil, unitFrame)
    f:SetSize(22, 22)
    f:SetPoint("CENTER", portraitOf(unitFrame), "BOTTOMLEFT", 6, 6)
    f:SetFrameLevel(unitFrame:GetFrameLevel() + 10)
    local tex = f:CreateTexture(nil, "OVERLAY")
    tex:SetAllPoints()
    tex:SetTexture(ICON)
    local mask = f:CreateMaskTexture()
    mask:SetAllPoints(tex)
    mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    tex:AddMaskTexture(mask)
    f:EnableMouse(true)
    f:SetScript("OnEnter", function(self)
        if not self.entry then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(string.format(L["Spitlist: %s"], self.entry.name), 1, 0.25, 0.25)
        GameTooltip:AddLine(self.entry.reason, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    f:SetScript("OnLeave", GameTooltip_Hide)
    f:Hide()
    f.unit = unit
    return f
end

local function update(unit)
    local f = icons[unit]
    if not f then return end
    local entry
    if ns:Settings().unitIcons and Data.store and ns.SafeBool(UnitIsPlayer(unit)) then
        local name, realm = UnitName(unit)
        name, realm = ns.SafeString(name), ns.SafeString(realm)
        if name then
            entry = Data:IsListed(name, Util.NormalizeRealm(realm) or ns.playerRealm)
        end
    end
    f.entry = entry
    f:SetShown(entry ~= nil)
end

function UnitIcons:UpdateAll()
    for unit in pairs(icons) do update(unit) end
end

function UnitIcons:Init()
    if TargetFrame then icons.target = createIcon(TargetFrame, "target") end
    if FocusFrame then icons.focus = createIcon(FocusFrame, "focus") end
    ns:RegisterEvent("PLAYER_TARGET_CHANGED", function() update("target") end)
    ns:RegisterEvent("PLAYER_FOCUS_CHANGED", function() update("focus") end)
    ns:On("ENTRIES_CHANGED", function() UnitIcons:UpdateAll() end)
    ns:On("STORE_READY", function() UnitIcons:UpdateAll() end)
    ns:On("SETTINGS_CHANGED", function() UnitIcons:UpdateAll() end)
end
