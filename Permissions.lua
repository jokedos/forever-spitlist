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

local roster = {}      -- [Util.CharacterKey] = rankIndex
local byFirst = {}     -- [lower first name] = { count, rank } for names that arrive without a surname
local rosterLoaded = false

function Permissions:Refresh()
    if not IsInGuild() then
        roster, byFirst, rosterLoaded = {}, {}, false
        return
    end
    local count = GetNumGuildMembers()
    if not count or count == 0 then return end
    local fresh, firsts = {}, {}
    for i = 1, count do
        local name, _, rankIndex = GetGuildRosterInfo(i)
        name = ns.SafeString(name)
        if name and type(rankIndex) == "number" and not ns.IsSecret(rankIndex) then
            if i <= 3 then ns:Debug("roster name #%d: %q", i, name) end
            local first, surname = Util.ParseCharacter(name)
            if first then
                fresh[Util.CharacterKey(first, surname)] = rankIndex
                local f = Util.Lower(first)
                local slot = firsts[f] or { count = 0 }
                slot.count, slot.rank, slot.hasSurname = slot.count + 1, rankIndex, surname ~= nil
                firsts[f] = slot
            end
        end
    end
    roster, byFirst = fresh, firsts
    if not rosterLoaded then
        rosterLoaded = true
        ns:Fire("ROSTER_READY")
    end
end

function Permissions:IsLoaded()
    return rosterLoaded
end

--- Guild rank index of a character, or nil if not found. A name without a surname
--- (as chat/addon senders may report it) matches when exactly one member has that first name.
function Permissions:RankOf(name)
    local first, surname = Util.ParseCharacter(name)
    if not first then return nil end
    local key = Util.CharacterKey(first, surname)
    if ns.playerKey and key == ns.playerKey then
        local _, _, rankIndex = GetGuildInfo("player")
        if type(rankIndex) == "number" and not ns.IsSecret(rankIndex) then return rankIndex end
    end
    if roster[key] then return roster[key] end
    -- formats can differ between sources (roster "First Last" vs. a sender without a
    -- surname, or the other way round): when one side has no surname, a unique first
    -- name is enough. Two different surnames never match.
    local slot = byFirst[Util.Lower(first)]
    if slot and slot.count == 1 and (not surname or not slot.hasSurname) then return slot.rank end
    return nil
end

--- Whispers carry catch-up sync. Accept them from guild members, and from anyone
--- while the roster isn't loaded yet (everything received is validated anyway).
function Permissions:AcceptsWhisperFrom(name)
    if not rosterLoaded then return true end
    return self:RankOf(name) ~= nil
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
    local actorKey = Util.KeyFromText(actor)
    if existing and actorKey and actorKey == Util.KeyFromText(existing.addedBy) then return true end
    local rank = Permissions:RankOf(actor)
    if rank == nil then
        return actorKey ~= ns.playerKey -- unknown peers yes, ourselves only if officer/adder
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
