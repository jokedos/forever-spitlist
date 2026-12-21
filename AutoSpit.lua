-- Spitlist: automatically /spit on spitlisted players when you focus (or optionally target) them.
-- DoEmote does not need a hardware event, so it can run from an event handler.

local _, ns = ...
local Util, Data = ns.Util, ns.Data

local AutoSpit = {}
ns.AutoSpit = AutoSpit

local PRUNE_AFTER = 24 * 60 * 60

local function cooldowns()
    SpitlistCharDB.spitCooldowns = SpitlistCharDB.spitCooldowns or {}
    return SpitlistCharDB.spitCooldowns
end

local function emote(token, targetName)
    -- DoEmote is deprecated since 12.0 in favour of C_ChatInfo.PerformEmote.
    local perform = C_ChatInfo and C_ChatInfo.PerformEmote
    if perform and pcall(perform, token, targetName) then return end
    if DoEmote then pcall(DoEmote, token, targetName) end
end

function AutoSpit:TrySpit(unit)
    local settings = ns:Settings()
    if not settings.autoSpit or not Data.store then return end
    if not ns.SafeBool(UnitExists(unit)) or not ns.SafeBool(UnitIsPlayer(unit)) then return end

    local name, realm = UnitName(unit)
    name, realm = ns.SafeString(name), ns.SafeString(realm)
    if not name then return end
    realm = Util.NormalizeRealm(realm)
    local entry = Data:IsListed(name, realm or ns.playerRealm)
    if not entry then return end

    local now = GetServerTime()
    local cd = cooldowns()
    if cd[entry.key] and now - cd[entry.key] < (settings.spitCooldown or 300) then return end
    cd[entry.key] = now

    -- emotes take a name; cross-realm players need "Name-Realm"
    emote("SPIT", realm and Util.FullName(name, realm) or name)
end

function AutoSpit:Prune()
    local now = GetServerTime()
    local cd = cooldowns()
    for key, at in pairs(cd) do
        if now - at > PRUNE_AFTER then cd[key] = nil end
    end
end

function AutoSpit:Init()
    self:Prune()
    ns:RegisterEvent("PLAYER_FOCUS_CHANGED", function() AutoSpit:TrySpit("focus") end)
    ns:RegisterEvent("PLAYER_TARGET_CHANGED", function()
        if ns:Settings().autoSpitOnTarget then AutoSpit:TrySpit("target") end
    end)
end
