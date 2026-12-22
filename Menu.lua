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
    "MENU_UNIT_RAID",
    "MENU_UNIT_ENEMY_PLAYER",
}

--- Works out which player a menu is for. Returns first, surname, class, or nil and why not.
--- Unit APIs may return secret values on Forever, so only a *known* "not a player"
--- hides the entry; an unknown (secret) answer still shows it.
local function resolveTarget(contextData)
    if type(contextData) ~= "table" then return nil, "no contextData" end
    local unit = ns.SafeString(contextData.unit)
    local first, surname, class

    if unit then
        if ns.SafeBool(UnitIsPlayer(unit)) == false then return nil, "unit is not a player" end
        if ns.SafeBool(UnitIsUnit(unit, "player")) == true then return nil, "unit is you" end
        first, surname = ns:UnitIdentity(unit)
        local _, classFile = UnitClass(unit)
        class = ns.SafeString(classFile)
    end
    if not first then
        -- no unit (or no usable unit name): fall back to the menu's own name fields;
        -- on Forever the "server" field may hold the surname
        local name, second = ns.SafeString(contextData.name), ns.SafeString(contextData.server)
        if not name then return nil, "no usable name (missing or secret)" end
        first, surname = Util.ParseCharacter(name)
        if not first then return nil, string.format("invalid name %q", name) end
        if not surname and second and Util.IsValidNamePart(second) then surname = Util.Capitalize(second) end
    end
    if Util.CharacterKey(first, surname) == ns.playerKey then return nil, "that's you" end
    return first, surname, class
end

local function describe(value)
    if ns.IsSecret(value) then return "<secret>" end
    return tostring(value)
end

local function modifyMenu(_owner, rootDescription, contextData)
    if ns.debug then
        local ctx = type(contextData) == "table" and contextData or {}
        ns:Debug("menu opened: tag=%s which=%s unit=%s name=%s server=%s",
            describe(rootDescription and rootDescription.tag), describe(ctx.which),
            describe(ctx.unit), describe(ctx.name), describe(ctx.server))
    end
    if not Data.store then return ns:Debug("menu: no data store yet (guild not resolved)") end
    local first, surname, class = resolveTarget(contextData)
    if not first then return ns:Debug("menu: skipped, %s", tostring(surname)) end

    rootDescription:CreateDivider()
    rootDescription:CreateTitle("Spitlist")

    local entry = Data:IsListed(first, surname)
    if not entry then
        rootDescription:CreateButton(L["Add to Spitlist…"], function()
            ns.Dialogs:ShowAdd(first, surname, class)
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
        local ok, err = pcall(Menu.ModifyMenu, tag, modifyMenu)
        if not ok then ns:Debug("Menu.ModifyMenu(%s) failed: %s", tag, tostring(err)) end
    end
end
