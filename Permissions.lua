-- Spitlist: guild roster cache and the edit/remove permission rule.
--
-- Rule: anyone in the guild may add. Editing or removing an entry is allowed for
-- the player who added it and for guild ranks 0..ns.OFFICER_MAX_RANK.
-- The rule is a constant (not a setting) so that every client accepts exactly
-- the same changes; otherwise the guild's copies would never converge.

local _, ns = ...
local Util = ns.Util

local Permissions = {}
ns.Permissions = Permissions

local roster = {}      -- [lower "Name-Realm"] = rankIndex
local rosterLoaded = false

function Permissions:Refresh()
    if not IsInGuild() then
        roster, rosterLoaded = {}, false
        return
    end
    local count = GetNumGuildMembers()
    if not count or count == 0 then return end
    local fresh = {}
    for i = 1, count do
        local name, _, rankIndex = GetGuildRosterInfo(i)
        name = ns.SafeString(name)
        if name and type(rankIndex) == "number" and not ns.IsSecret(rankIndex) then
            local key = Util.KeyFromFull(name, ns.playerRealm)
            if key then fresh[key] = rankIndex end
        end
    end
    roster = fresh
    if not rosterLoaded then
        rosterLoaded = true
        ns:Fire("ROSTER_READY")
    end
end

function Permissions:IsLoaded()
    return rosterLoaded
end

function Permissions:RankOf(fullName)
    local key = Util.KeyFromFull(fullName, ns.playerRealm)
    if not key then return nil end
    if ns.playerKey and key == ns.playerKey then
        local _, _, rankIndex = GetGuildInfo("player")
        if type(rankIndex) == "number" and not ns.IsSecret(rankIndex) then return rankIndex end
    end
    return roster[key]
end

function Permissions:IsGuildMember(fullName)
    return self:RankOf(fullName) ~= nil
end

function Permissions:IsOfficer(fullName)
    local rank = self:RankOf(fullName)
    return rank ~= nil and rank <= ns.OFFICER_MAX_RANK
end

--- The permission hook used by Data. `existing` is the entry being changed.
--- Actors we can't find in the roster (left the guild, roster not loaded) are
--- accepted: we can't verify them, and rejecting would block convergence.
function Permissions.CanModify(actor, existing)
    if existing and Util.SameName(actor, existing.addedBy) then return true end
    local rank = Permissions:RankOf(actor)
    if rank == nil then
        return not Util.SameName(actor, ns.playerFull) -- unknown peers yes, ourselves only if officer/adder
    end
    return rank <= ns.OFFICER_MAX_RANK
end

--- Can the local player edit/remove this entry? (Drives which buttons the UI shows.)
function Permissions:CanLocalModify(entry)
    return Permissions.CanModify(ns.playerFull, entry)
end

function Permissions:RequestRoster()
    if IsInGuild() and C_GuildInfo and C_GuildInfo.GuildRoster then
        C_GuildInfo.GuildRoster()
    end
end

function Permissions:Init()
    ns:RegisterEvent("GUILD_ROSTER_UPDATE", function() Permissions:Refresh() end)
    ns.Data:SetPermissionCheck(Permissions.CanModify)
    self:RequestRoster()
end
