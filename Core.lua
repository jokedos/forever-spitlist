-- Spitlist: startup, saved variables, guild scoping and slash commands. Loaded last.

local ADDON_NAME, ns = ...
local Util, Data, L = ns.Util, ns.Data, ns.L

local DB_VERSION = 1
local HELLO_DELAY = 10       -- seconds after the roster is known
local HELLO_FALLBACK = 30    -- send HELLO even if the roster never arrives
local CHAMPION_DELAY = 25    -- after login: give the sync a moment, then announce the frog of the day

---------------------------------------------------------------------------
-- Saved variables
---------------------------------------------------------------------------

local function migrate(db)
    -- future schema changes go here, keyed on db.version
    db.version = DB_VERSION
end

local function initDB()
    SpitlistDB = SpitlistDB or {}
    local db = SpitlistDB
    db.version = db.version or DB_VERSION
    db.guilds = db.guilds or {}
    db.settings = db.settings or {}
    for key, value in pairs(ns.DEFAULTS) do
        if db.settings[key] == nil then db.settings[key] = value end
    end
    migrate(db)

    SpitlistCharDB = SpitlistCharDB or {}
    SpitlistCharDB.spitCooldowns = SpitlistCharDB.spitCooldowns or {}
end

---------------------------------------------------------------------------
-- Guild scoping: every guild has its own list.
---------------------------------------------------------------------------

local helloScheduled = false

local function scheduleHello()
    if helloScheduled then return end
    helloScheduled = true
    C_Timer.After(HELLO_DELAY, function() ns.Comm:SendHello(true) end)
end

--- Returns the guild key, false while guild info is still loading, nil when guildless.
local function currentGuildKey()
    if not IsInGuild() then return nil end
    local guildName, _, _, guildRealm = GetGuildInfo("player")
    guildName = ns.SafeString(guildName)
    if not guildName then return false end
    local realm = Util.NormalizeRealm(ns.SafeString(guildRealm)) or ns.playerRealm
    if not realm then return false end -- own realm not known yet; retry later
    return guildName .. "-" .. realm
end

local function resolveGuild()
    local key = currentGuildKey()
    if key == false then return end -- try again on the next guild event
    if key == ns.guildKey and Data.store then return end

    ns.guildKey = key
    local storeKey = key or "__noguild"
    SpitlistDB.guilds[storeKey] = SpitlistDB.guilds[storeKey] or Data.NewStore()
    Data:SetStore(SpitlistDB.guilds[storeKey])
    ns:Fire("STORE_READY")
    ns:Fire("ENTRIES_CHANGED")
    ns:Fire("KILLS_CHANGED")

    if key then
        helloScheduled = false
        ns.Permissions:RequestRoster()
        if ns.Permissions:IsLoaded() then scheduleHello() end
        C_Timer.After(HELLO_FALLBACK, scheduleHello)
    end
end

---------------------------------------------------------------------------
-- Slash commands. Note: /spit is the game's own emote, so we use /spitlist and /spl.
---------------------------------------------------------------------------

local function printHelp()
    ns:Print(L["Commands:"])
    local lines = {
        "/spitlist — " .. L["open or close the window"],
        "/spitlist add <name> [reason] — " .. L["add a player"],
        "/spitlist remove <name> — " .. L["remove a player"],
        "/spitlist check <name> — " .. L["show why a player is listed"],
        "/spitlist claim <name> — " .. L["claim a kill you made"],
        "/spitlist top — " .. L["show the scoreboard"],
        "/spitlist today — " .. L["show the frog of the day"],
        "/spitlist sync — " .. L["sync with guild mates now"],
        "/spitlist config — " .. L["open settings"],
    }
    for _, line in ipairs(lines) do DEFAULT_CHAT_FRAME:AddMessage("   " .. line) end
end

local function keyFromArg(arg)
    local name, realm = ns:ResolveName(arg or "")
    if name and realm then return Util.Key(name, realm), name end
end

local commands = {}

function commands.add(rest)
    local target, reason = rest:match("^([^ ]+) *(.-)$")
    if not target then return ns.Dialogs:ShowAddByName() end
    local name, realm = ns:ResolveName(target)
    if not name or not realm then return ns:Print(L["That isn't a valid character name."]) end
    if reason == "" then
        ns.Dialogs:ShowAdd(name, realm)
    else
        ns:AddPlayer(name, realm, reason)
    end
end

function commands.remove(rest)
    local key, name = keyFromArg(rest)
    local entry = key and Data:GetEntry(key)
    if not entry then return ns:Print(string.format(L["%s is not on the Spitlist."], name or rest)) end
    ns.Dialogs:ShowRemove(entry)
end

function commands.check(rest)
    local key, name = keyFromArg(rest)
    local entry = key and Data:GetEntry(key)
    if not entry then return ns:Print(string.format(L["%s is not on the Spitlist."], name or rest)) end
    ns:Print(string.format(L["%s: \"%s\" (added by %s on %s)"], entry.name, entry.reason,
        Util.ShortName(entry.addedBy), date("%Y-%m-%d", entry.addedAt)))
end

function commands.claim(rest)
    local key = keyFromArg(rest)
    if key then ns:ClaimKill(key) end
end

function commands.today() ns.Notify:DailyChampion() end

function commands.top()
    local rows = Data:Scoreboard()
    if #rows == 0 then return ns:Print(L["No spittables killed yet. Go get them!"]) end
    ns:Print(L["Spittable kills:"])
    for i = 1, math.min(#rows, 5) do
        local r = rows[i]
        DEFAULT_CHAT_FRAME:AddMessage(string.format("   %d. %s — %d (%d killing blows)",
            i, Util.ShortName(r.killer), r.kills, r.killingBlows))
    end
end

function commands.sync()
    if not ns.guildKey then return ns:Print(L["You need to be in a guild to sync."]) end
    ns.Comm:SendHello(true)
    ns:Print(L["Asked guild mates for updates."])
end

function commands.debug()
    ns.debug = not ns.debug
    ns:Print("debug " .. (ns.debug and "ON" or "OFF"))
    if not ns.debug then return end
    local _, _, _, interface = GetBuildInfo()
    ns:Debug("interface=%s version=%s", tostring(interface), tostring(ns.version))
    ns:Debug("realm APIs: GetNormalizedRealmName=%q GetRealmName=%q UnitFullName=%q",
        tostring(GetNormalizedRealmName and GetNormalizedRealmName()), tostring(GetRealmName and GetRealmName()),
        tostring(UnitFullName and select(2, UnitFullName("player"))))
    ns:Debug("player=%s realm=%s (from %s) guildKey=%s store=%s roster=%s",
        tostring(ns.playerFull), tostring(ns.playerRealm), tostring(ns.realmSource), tostring(ns.guildKey),
        tostring(Data.store ~= nil), tostring(ns.Permissions:IsLoaded()))
    ns:Debug("Menu.ModifyMenu=%s TooltipDataProcessor=%s C_EncodingUtil=%s PerformEmote=%s",
        tostring(Menu and Menu.ModifyMenu ~= nil), tostring(TooltipDataProcessor ~= nil),
        tostring(C_EncodingUtil ~= nil), tostring(C_ChatInfo and C_ChatInfo.PerformEmote ~= nil))
    ns:Debug("Now right-click a player's portrait; each menu that opens is logged here.")
end

function commands.config() ns.SettingsPanel:Open() end
commands.settings = commands.config
commands.options = commands.config
commands.help = printHelp

local function onSlash(msg)
    local cmd, rest = Util.Trim(msg or ""):match("^([^ ]*) *(.-)$")
    cmd = Util.Lower(cmd or "")
    if cmd == "" then return ns.UI:Toggle() end
    local handler = commands[cmd]
    if handler then handler(rest or "") else printHelp() end
end

SLASH_SPITLIST1 = "/spitlist"
SLASH_SPITLIST2 = "/spl"
SlashCmdList.SPITLIST = onSlash

---------------------------------------------------------------------------
-- Addon compartment (the minimap addon button)
---------------------------------------------------------------------------

function Spitlist_OnAddonCompartmentClick(_, button)
    if button == "RightButton" then
        ns.SettingsPanel:Open()
    else
        ns.UI:Toggle()
    end
end

function Spitlist_OnAddonCompartmentEnter(_, menuButtonFrame)
    GameTooltip:SetOwner(menuButtonFrame, "ANCHOR_LEFT")
    GameTooltip:AddLine("Spitlist")
    GameTooltip:AddLine(string.format(L["%d players listed"], Data:Count()), 1, 1, 1)
    GameTooltip:AddLine(L["Left-click: open  Right-click: settings"], 0.7, 0.7, 0.7)
    GameTooltip:Show()
end

function Spitlist_OnAddonCompartmentLeave()
    GameTooltip:Hide()
end

---------------------------------------------------------------------------
-- Startup
---------------------------------------------------------------------------

ns:RegisterEvent("ADDON_LOADED", function(_, loaded)
    if loaded ~= ADDON_NAME then return end
    initDB()
    local version = C_AddOns and C_AddOns.GetAddOnMetadata(ADDON_NAME, "Version")
    ns.version = (version and not version:find("@")) and version or "dev"
end)

ns:RegisterEvent("PLAYER_LOGIN", function()
    ns:GetPlayerRealm() -- sets playerRealm/playerFull/playerKey; retried later if the realm isn't known yet

    ns.Permissions:Init()
    ns.Comm:Init()
    ns.Notify:Init()
    ns.MenuHooks:Init()
    ns.AutoSpit:Init()
    ns.Kills:Init()
    ns.UI:Init()
    ns.Tooltip:Init()
    ns.UnitIcons:Init()
    ns.Nameplates:Init()
    ns.SettingsPanel:Init()

    ns:On("ROSTER_READY", function() if ns.guildKey then scheduleHello() end end)
    resolveGuild()
    C_Timer.After(CHAMPION_DELAY, function() ns.Notify:DailyChampion() end)
end)

ns:RegisterEvent("PLAYER_ENTERING_WORLD", function()
    ns.worldEntered = true
    if not ns.playerRealm and ns:GetPlayerRealm() then resolveGuild() end
end)
ns:RegisterEvent("PLAYER_GUILD_UPDATE", function() if ns.playerFull then resolveGuild() end end)
ns:RegisterEvent("GUILD_ROSTER_UPDATE", function() if ns.playerFull then resolveGuild() end end)
