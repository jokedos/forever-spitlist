-- Spitlist: startup, saved variables, guild scoping and slash commands. Loaded last.

local ADDON_NAME, ns = ...
local Util, Data, L = ns.Util, ns.Data, ns.L

local DB_VERSION = 2
local HELLO_DELAY = 10       -- seconds after the roster is known
local HELLO_FALLBACK = 30    -- send HELLO even if the roster never arrives
local CHAMPION_DELAY = 25    -- after login: give the sync a moment, then show today's top spitter

---------------------------------------------------------------------------
-- Saved variables
---------------------------------------------------------------------------

local function migrate(db)
    -- v2: players are identified by first name + surname instead of Name-Realm.
    -- Clean break (agreed): old test data is dropped rather than converted.
    if db.version < 2 then
        db.guilds = {}
        ns.migrationNotice = true
    end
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
    local guildName = ns.SafeString((GetGuildInfo("player")))
    if not guildName then return false end
    return guildName -- Forever guilds span the region; the backend realm is irrelevant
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

function ns:IsTrialAccount()
    local trial = IsTrialAccount and IsTrialAccount()
    local veteran = IsVeteranTrialAccount and IsVeteranTrialAccount()
    return ns.SafeBool(trial) == true or ns.SafeBool(veteran) == true
end

---------------------------------------------------------------------------
-- Slash commands. Note: /spit is the game's own emote, so we use /spitlist and /spl.
---------------------------------------------------------------------------

local function printHelp()
    ns:Print(L["Commands:"])
    local lines = {
        "/spitlist — " .. L["open or close the window"],
        "/spitlist add <first surname>[: reason] — " .. L["add a player, e.g. /spl add Elroy Jenkins: ninja looter"],
        "/spitlist remove <name> — " .. L["remove a player"],
        "/spitlist check <name> — " .. L["show why a player is listed"],
        "/spitlist claim <name> — " .. L["claim a kill you made"],
        "/spitlist top — " .. L["show the scoreboard"],
        "/spitlist today — " .. L["show today's top spitter"],
        "/spitlist sync — " .. L["sync with guild mates now"],
        "/spitlist plates — " .. L["check what the nameplate markers see"],
        "/spitlist ping — " .. L["list guild mates running Spitlist (tests sync)"],
        "/spitlist config — " .. L["open settings"],
    }
    for _, line in ipairs(lines) do DEFAULT_CHAT_FRAME:AddMessage("   " .. line) end
end

local function keyFromArg(arg)
    local first, surname = ns:ResolveName(arg or "")
    if first then return Util.CharacterKey(first, surname), Util.DisplayName(first, surname) end
end

local function displayOf(entry)
    return Util.DisplayName(entry.first, entry.surname)
end

local commands = {}

--- /spitlist add Elroy Jenkins: reason   (no colon: opens the reason popup)
function commands.add(rest)
    if rest == "" then return ns.Dialogs:ShowAddByName() end
    local target, reason = rest:match("^([^:]+):(.*)$")
    target, reason = Util.Trim(target or rest), Util.Trim(reason or "")
    local first, surname = ns:ResolveName(target)
    if not first then
        return ns:Print(string.format(
            L["\"%s\" isn't a valid character name. Use the first name and surname, e.g. Elroy Jenkins."], target))
    end
    if reason == "" then
        ns.Dialogs:ShowAdd(first, surname)
    else
        ns:AddPlayer(first, surname, reason)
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
    ns:Print(string.format(L["%s: \"%s\" (added by %s on %s)"], displayOf(entry), entry.reason,
        Util.ShortName(entry.addedBy), date("%Y-%m-%d", entry.addedAt)))
end

function commands.claim(rest)
    local key = keyFromArg(rest)
    if key then ns:ClaimKill(key) end
end

function commands.today() ns.Notify:DailyChampion() end

function commands.top()
    local rows = Data:Scoreboard()
    if #rows == 0 then return ns:Print(L["No kills recorded yet."]) end
    ns:Print(L["Kills on spitlisted players:"])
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
    local first, second = UnitName("player")
    ns:Debug("UnitName(player)=%q, %q  GetNormalizedRealmName=%q",
        tostring(first), tostring(second), tostring(GetNormalizedRealmName and GetNormalizedRealmName()))
    ns:Debug("player=%s key=%s guildKey=%s store=%s roster=%s",
        tostring(ns.playerFull), tostring(ns.playerKey), tostring(ns.guildKey),
        tostring(Data.store ~= nil), tostring(ns.Permissions:IsLoaded()))
    ns:Debug("Menu.ModifyMenu=%s TooltipDataProcessor=%s PerformEmote=%s",
        tostring(Menu and Menu.ModifyMenu ~= nil), tostring(TooltipDataProcessor ~= nil),
        tostring(C_ChatInfo and C_ChatInfo.PerformEmote ~= nil))
    ns:Debug("comms: trial/veteran account=%s compression=%s queued=%d",
        tostring(ns:IsTrialAccount()), ns.Comm.canCompress and "ok" or "off", ns.Comm:PendingCount())
    ns:Debug("Now right-click a player's portrait; each menu that opens is logged here.")
end

function commands.plates() ns.Nameplates:Diagnose() end

function commands.ping() ns.Comm:Ping() end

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
    ns:LoadPlayerIdentity() -- first name + surname; retried on PLAYER_ENTERING_WORLD if not ready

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
    if ns.playerFull then resolveGuild() end
    C_Timer.After(CHAMPION_DELAY, function() ns.Notify:DailyChampion() end)
    if ns:IsTrialAccount() then
        ns:Print(L["Trial and Veteran accounts can't send addon messages on Forever: you'll receive the list, "
            .. "but your own changes can't reach the guild."])
    end
    if ns.migrationNotice then
        ns:Print(L["Updated for Forever names (first name + surname). The old test list was cleared; "
            .. "ask a guild mate with v0.5+ to /spitlist sync."])
    end
end)

ns:RegisterEvent("PLAYER_ENTERING_WORLD", function()
    if not ns.playerFull and ns:LoadPlayerIdentity() then resolveGuild() end
end)
ns:RegisterEvent("PLAYER_GUILD_UPDATE", function() if ns.playerFull then resolveGuild() end end)
ns:RegisterEvent("GUILD_ROSTER_UPDATE", function() if ns.playerFull then resolveGuild() end end)
