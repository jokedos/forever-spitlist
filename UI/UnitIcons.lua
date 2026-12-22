-- Spitlist: a small button on the target and focus portraits.
--   * listed player   -> spit marker (tooltip shows the reason; click opens the list)
--   * unlisted player -> dimmed frog "quick add" button (click -> reason popup, name pre-filled)
-- The buttons are our own children of Blizzard's unit frames and never modify them,
-- so this stays taint-free and also works in combat.

local _, ns = ...
local Util, Data, L, Theme = ns.Util, ns.Data, ns.L, ns.Theme

local UnitIcons = {}
ns.UnitIcons = UnitIcons

local SIZE = 24
local IDLE_ALPHA = 0.55
local buttons = {} -- [unit] = button

local function portraitOf(unitFrame)
    local container = unitFrame.TargetFrameContainer
    return (container and container.Portrait) or unitFrame.portrait or unitFrame
end

--- Who is shown in `unit`? Returns name, realm, class, or nil if not a usable other player.
local function playerIn(unit)
    if not ns.SafeBool(UnitExists(unit)) then return nil end
    if ns.SafeBool(UnitIsPlayer(unit)) == false then return nil end -- secret = unknown: allow
    if ns.SafeBool(UnitIsUnit(unit, "player")) == true then return nil end
    local name, realm = UnitName(unit)
    name, realm = ns.SafeString(name), ns.SafeString(realm)
    if not name or not Util.IsValidName(name) then return nil end
    realm = Util.NormalizeRealm(realm) or ns:GetPlayerRealm()
    if not realm then return nil end
    local _, classFile = UnitClass(unit)
    return name, realm, ns.SafeString(classFile)
end

local function showTooltip(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if self.entry then
        GameTooltip:AddLine(string.format(L["Spitlist: %s"], self.entry.name), Theme.RGB("tongue"))
        GameTooltip:AddLine(self.entry.reason, 1, 1, 1, true)
        GameTooltip:AddLine(string.format(L["added by %s"], Util.ShortName(self.entry.addedBy)), Theme.RGB("reed"))
        GameTooltip:AddLine(L["Click to open the Spitlist"], Theme.RGB("reed"))
    elseif self.target then
        GameTooltip:AddLine(L["Add to Spitlist"], Theme.RGB("lily"))
        GameTooltip:AddLine(string.format(L["Click to spit %s onto the list."], self.target.name), 1, 1, 1, true)
    end
    GameTooltip:Show()
end

local function createButton(unitFrame, unit)
    local b = CreateFrame("Button", nil, unitFrame)
    b:SetSize(SIZE, SIZE)
    b:SetPoint("CENTER", portraitOf(unitFrame), "BOTTOMLEFT", 6, 6)
    b:SetFrameLevel(unitFrame:GetFrameLevel() + 10)

    -- lily-green ring behind a round icon
    b.ring = Theme.RoundIcon(b, Theme.WHITE, SIZE, "ARTWORK")
    b.ring:SetPoint("CENTER")
    b.icon = Theme.RoundIcon(b, Theme.ICON_FROG, SIZE - 4, "OVERLAY")
    b.icon:SetPoint("CENTER")

    b:RegisterForClicks("LeftButtonUp")
    b:SetScript("OnClick", function(self)
        if self.entry then
            ns.UI:Show("list")
        elseif self.target then
            ns.Dialogs:ShowAdd(self.target.name, self.target.realm, self.target.class)
        end
    end)
    b:SetScript("OnEnter", function(self)
        if not self.entry then self:SetAlpha(1) end
        showTooltip(self)
    end)
    b:SetScript("OnLeave", function(self)
        if not self.entry then self:SetAlpha(IDLE_ALPHA) end
        GameTooltip_Hide()
    end)
    b:Hide()
    return b
end

local function setMode(b, mode)
    if mode == "listed" then
        b.icon:SetTexture(Theme.ICON_SPIT)
        b.icon:SetDesaturated(false)
        b.ring:SetVertexColor(Theme.RGB("tongue"))
        b:SetAlpha(1)
    else
        b.icon:SetTexture(Theme.ICON_FROG)
        b.icon:SetDesaturated(true)
        b.ring:SetVertexColor(Theme.RGB("moss"))
        b:SetAlpha(b:IsMouseOver() and 1 or IDLE_ALPHA)
    end
end

local function update(unit)
    local b = buttons[unit]
    if not b then return end
    b.entry, b.target = nil, nil
    local settings = ns:Settings()
    local name, realm, class
    if Data.store then name, realm, class = playerIn(unit) end

    if name then
        local entry = Data:IsListed(name, realm)
        if entry and settings.unitIcons then
            b.entry = entry
            setMode(b, "listed")
        elseif not entry and settings.quickAddButton then
            b.target = { name = name, realm = realm, class = class }
            setMode(b, "add")
        end
    end
    b:SetShown(b.entry ~= nil or b.target ~= nil)
    if b:IsShown() and b:IsMouseOver() then showTooltip(b) end
end

function UnitIcons:UpdateAll()
    for unit in pairs(buttons) do update(unit) end
end

function UnitIcons:Init()
    if TargetFrame then buttons.target = createButton(TargetFrame, "target") end
    if FocusFrame then buttons.focus = createButton(FocusFrame, "focus") end
    ns:RegisterEvent("PLAYER_TARGET_CHANGED", function() update("target") end)
    ns:RegisterEvent("PLAYER_FOCUS_CHANGED", function() update("focus") end)
    ns:On("ENTRIES_CHANGED", function() UnitIcons:UpdateAll() end)
    ns:On("STORE_READY", function() UnitIcons:UpdateAll() end)
    ns:On("SETTINGS_CHANGED", function() UnitIcons:UpdateAll() end)
end
