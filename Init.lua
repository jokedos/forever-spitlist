-- Spitlist: namespace, constants, compatibility shims, event + callback plumbing.
-- Loaded first (after libraries). Everything else hangs off the private addon table `ns`.

local ADDON_NAME, ns = ...

-- The one intentional global: a handle for debugging (/dump Spitlist) and for other addons.
_G.Spitlist = ns

ns.name = ADDON_NAME
ns.PREFIX = "SPITLIST"          -- addon message prefix (max 16 chars)
ns.PROTOCOL = 2                 -- bump when the wire format changes incompatibly
ns.MIN_PROTOCOL = 2             -- oldest protocol we still understand (2 = first name + surname identity)
ns.OFFICER_MAX_RANK = 1         -- guild rank index <= this may edit/remove anyone's entries (0 = GM)
ns.RELEASES_URL = "https://github.com/jokedos/forever-spitlist/releases" -- shown in update notices

---------------------------------------------------------------------------
-- Localization: keys are the English strings; a locale file may override them.
---------------------------------------------------------------------------
ns.L = setmetatable({}, { __index = function(_, key) return key end })

---------------------------------------------------------------------------
-- Secret-value helpers (Midnight-era restrictions, also active on Forever).
-- Comparing, indexing or boolean-testing a secret throws, so every value that
-- comes from a unit API passes through these before we use it.
---------------------------------------------------------------------------
local issecretvalue = _G.issecretvalue

function ns.IsSecret(value)
    return issecretvalue ~= nil and issecretvalue(value) == true
end

--- Returns `value` if it is a usable (non-secret, non-empty) string, else nil.
function ns.SafeString(value)
    if value == nil or ns.IsSecret(value) or type(value) ~= "string" or value == "" then
        return nil
    end
    return value
end

--- Returns true/false for a usable boolean, nil when the value is secret or missing.
function ns.SafeBool(value)
    if value == nil or ns.IsSecret(value) then
        return nil
    end
    return value and true or false
end

---------------------------------------------------------------------------
-- Event dispatch: several modules may listen to the same event.
---------------------------------------------------------------------------
local eventFrame = CreateFrame("Frame")
local eventHandlers = {}

eventFrame:SetScript("OnEvent", function(_, event, ...)
    local list = eventHandlers[event]
    if not list then return end
    for i = 1, #list do
        list[i](event, ...)
    end
end)

--- Registers `handler(event, ...)` for `event`. Returns false if the event
--- does not exist on this client (e.g. an API that Forever doesn't have).
function ns:RegisterEvent(event, handler)
    if C_EventUtils and C_EventUtils.IsEventValid and not C_EventUtils.IsEventValid(event) then
        return false
    end
    if not eventHandlers[event] then
        local ok = pcall(eventFrame.RegisterEvent, eventFrame, event)
        if not ok then return false end
        eventHandlers[event] = {}
    end
    table.insert(eventHandlers[event], handler)
    return true
end

---------------------------------------------------------------------------
-- Internal callbacks between modules (data changed -> UI refresh, ...).
---------------------------------------------------------------------------
local callbacks = {}

function ns:On(name, fn)
    callbacks[name] = callbacks[name] or {}
    table.insert(callbacks[name], fn)
end

function ns:Fire(name, ...)
    local list = callbacks[name]
    if not list then return end
    for i = 1, #list do
        local ok, err = pcall(list[i], ...)
        if not ok then geterrorhandler()(err) end
    end
end

---------------------------------------------------------------------------
-- Chat output
---------------------------------------------------------------------------
ns.CHAT_PREFIX = "|cff9acd32Spitlist|r: "

function ns:Print(message)
    DEFAULT_CHAT_FRAME:AddMessage(ns.CHAT_PREFIX .. message)
end

--- Debug output, enabled with /spitlist debug (not saved; resets on /reload).
function ns:Debug(fmt, ...)
    if not ns.debug then return end
    local ok, text = pcall(string.format, fmt, ...)
    DEFAULT_CHAT_FRAME:AddMessage("|cff888888Spitlist debug:|r " .. (ok and text or fmt))
end

function ns:Settings()
    return SpitlistDB and SpitlistDB.settings or ns.DEFAULTS
end

ns.DEFAULTS = {
    notify = true,            -- chat line when a guild mate adds/removes/updates
    notifySound = true,       -- sound on new entries
    showReason = true,        -- include the reason in notifications
    killNotify = true,        -- chat line when someone kills a spitlisted player
    tooltip = true,           -- extra tooltip line on listed players
    unitIcons = true,         -- spit marker on target/focus portraits of listed players
    nameplateMarker = true,   -- pulsing spit icon above spitlisted players' nameplates
    quickAddButton = true,    -- frog button on target/focus portraits to add unlisted players
    groupWarn = true,         -- warn when a listed player joins your group
    whisperWarn = true,       -- warn when a listed player whispers/invites you
    autoSpit = true,          -- /spit when you focus a listed player
    autoSpitOnTarget = false, -- ... also when you target one
    spitCooldown = 300,       -- seconds between auto-spits on the same player
    dailyChampion = true,     -- "top spitter today" message after login
}
