-- Spitlist: right-click entries on player unit frames, via the Blizzard Menu API.
-- Menu.ModifyMenu appends to Blizzard's menus without replacing their handlers (no taint).

local _, ns = ...
local Util, Data, L = ns.Util, ns.Data, ns.L

local MenuHooks = {}
ns.MenuHooks = MenuHooks

-- Unit-frame menus (target, focus, party, raid, enemy players).
-- Verify/extend in game: open a menu and run  /run Menu.PrintOpenMenuTags()
-- Chat-name menus would be "MENU_UNIT_FRIEND"; guild roster "MENU_UNIT_GUILD".
MenuHooks.TAGS = {
    "MENU_UNIT_TARGET",
    "MENU_UNIT_FOCUS",
    "MENU_UNIT_PLAYER",
    "MENU_UNIT_PARTY",
    "MENU_UNIT_RAID_PLAYER",
    "MENU_UNIT_ENEMY_PLAYER",
}

--- Works out which player a menu is for. Returns name, realm, class or nil.
local function resolveTarget(contextData)
    if type(contextData) ~= "table" then return nil end
    local unit = ns.SafeString(contextData.unit)
    local name = ns.SafeString(contextData.name)
    local realm = ns.SafeString(contextData.server)
    local class

    if unit then
        if not ns.SafeBool(UnitIsPlayer(unit)) then return nil end
        if ns.SafeBool(UnitIsUnit(unit, "player")) then return nil end
        if not name then
            local n, r = UnitName(unit)
            name, realm = ns.SafeString(n), ns.SafeString(r)
        end
        local _, classFile = UnitClass(unit)
        class = ns.SafeString(classFile)
    end
    if not name then return nil end

    local n, r = Util.SplitFullName(name, Util.NormalizeRealm(realm) or ns.playerRealm)
    if not n or not r or not Util.IsValidName(n) then return nil end
    if Util.SameName(Util.FullName(n, r), ns.playerFull) then return nil end
    return n, r, class
end

local function modifyMenu(_, rootDescription, contextData)
    if not Data.store then return end
    local name, realm, class = resolveTarget(contextData)
    if not name then return end

    rootDescription:CreateDivider()
    rootDescription:CreateTitle("Spitlist")

    local entry = Data:IsListed(name, realm)
    if not entry then
        rootDescription:CreateButton(L["Add to Spitlist…"], function()
            ns.Dialogs:ShowAdd(name, realm, class)
        end)
        return
    end

    if ns.Permissions:CanLocalModify(entry) then
        rootDescription:CreateButton(L["Edit Spitlist reason…"], function() ns.Dialogs:ShowEdit(entry) end)
        rootDescription:CreateButton(L["Remove from Spitlist"], function() ns.Dialogs:ShowRemove(entry) end)
    else
        rootDescription:CreateButton(L["On the Spitlist: "] .. entry.reason, function() ns.UI:Show("list") end)
    end
    rootDescription:CreateButton(L["I killed them (claim)"], function() ns:ClaimKill(entry.key) end)
end

function MenuHooks:Init()
    if not (Menu and Menu.ModifyMenu) then
        ns:Print(L["The right-click menu API is not available on this client; use /spitlist add."])
        return
    end
    for _, tag in ipairs(self.TAGS) do
        Menu.ModifyMenu(tag, modifyMenu)
    end
end
