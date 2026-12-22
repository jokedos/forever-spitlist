-- Spitlist: user-level actions and player identity. UI, menus, dialogs and slash
-- commands call these; they update the data, broadcast to the guild and give feedback.

local _, ns = ...
local Util, Data, L = ns.Util, ns.Data, ns.L

local format = string.format

local ERRORS = {
    ["invalid-name"] = "That isn't a valid character name.",
    ["no-reason"] = "Please enter a reason.",
    ["exists"] = "%s is already on the Spitlist.",
    ["not-found"] = "%s is not on the Spitlist.",
    ["denied"] = "Only the player who added %s or an officer can change this entry.",
    ["invalid"] = "That entry could not be saved.",
    ["no-store"] = "Spitlist isn't ready yet. Try again in a moment.",
}

local function fail(reason, who)
    ns:Print("|cffff6060" .. format(L[ERRORS[reason] or reason], who or "?") .. "|r")
end

local function ready()
    if Data.store then return true end
    fail("no-store")
    return false
end

---------------------------------------------------------------------------
-- Identity. On Forever, UnitName(unit) returns first name and SURNAME (where
-- retail returns name and realm). A second value that isn't a valid name part
-- (e.g. a backend realm with digits) is ignored.
---------------------------------------------------------------------------

--- First name, surname of the player shown in `unit`, or nil (missing/secret/invalid).
function ns:UnitIdentity(unit)
    local first, second = UnitName(unit)
    first, second = ns.SafeString(first), ns.SafeString(second)
    if not first then return nil end
    local f, s = Util.ParseCharacter(first) -- the first value may already be "First Surname"
    if not f then return nil end
    if not s and second and Util.IsValidNamePart(second) then
        s = Util.Capitalize(second)
    end
    return f, s
end

--- Sets ns.playerFirst/playerSurname/playerFull/playerKey from the logged-in character.
function ns:LoadPlayerIdentity()
    if ns.playerFull then return ns.playerFull end
    local first, surname = ns:UnitIdentity("player")
    if not first then return nil end
    ns.playerFirst, ns.playerSurname = first, surname
    ns.playerFull = Util.DisplayName(first, surname)
    ns.playerKey = Util.CharacterKey(first, surname)
    return ns.playerFull
end

--- Parses a typed or pasted name ("Elroy", "Elroy Jenkins"). Returns first, surname or nil.
function ns:ResolveName(text)
    return Util.ParseCharacter(text)
end

---------------------------------------------------------------------------
-- Actions
---------------------------------------------------------------------------

function ns:AddPlayer(first, surname, reason, class)
    if not ready() then return end
    local entry, err = Data:Add(first, surname, reason, ns.playerFull, GetServerTime(), class)
    if not entry then return fail(err, Util.DisplayName(first, surname or nil)) end
    ns.Comm:BroadcastEntry(entry)
    ns:Fire("ENTRIES_CHANGED")
    ns:Print(format(L["Added %s to the Spitlist."],
        ns.Notify.PlayerLink(Util.DisplayName(entry.first, entry.surname), entry.class)))
    return entry
end

local function displayOf(entry, fallback)
    return entry and Util.DisplayName(entry.first, entry.surname) or fallback
end

function ns:EditReason(key, reason)
    if not ready() then return end
    local current = Data:GetEntry(key)
    local entry, err = Data:UpdateReason(key, reason, ns.playerFull, GetServerTime())
    if not entry then return fail(err, displayOf(current, key)) end
    ns.Comm:BroadcastEntry(entry)
    ns:Fire("ENTRIES_CHANGED")
    ns:Print(format(L["Updated the reason for %s."], displayOf(entry)))
    return entry
end

function ns:RemovePlayer(key)
    if not ready() then return end
    local current = Data:GetEntry(key)
    local entry, err = Data:Remove(key, ns.playerFull, GetServerTime())
    if not entry then return fail(err, displayOf(current, key)) end
    ns.Comm:BroadcastEntry(entry)
    ns:Fire("ENTRIES_CHANGED")
    ns:Print(format(L["Removed %s from the Spitlist."], displayOf(entry)))
    return entry
end

--- Records a kill by the local player. Called by Kills.lua (detected) or by a manual claim.
function ns:RecordKill(first, surname, killingBlow, claimed)
    if not Data.store or not ns.playerFull or not Data:IsListed(first, surname) then return end
    local zone = ns.SafeString(GetRealZoneText and GetRealZoneText())
    local kill = Data.BuildKill(ns.playerFull, first, surname, GetServerTime(), killingBlow, claimed, zone)
    local kind, stored = Data:MergeKill(kill, GetServerTime())
    if not kind then return end
    ns.Comm:BroadcastKill(stored)
    ns:Fire("KILLS_CHANGED")
    if kind == "new" then ns.Notify:Kill(stored, true) end
    return stored
end

local lastClaim = {}
local CLAIM_COOLDOWN = 300

function ns:ClaimKill(key)
    if not ready() then return end
    local entry = Data:GetEntry(key)
    if not entry then return fail("not-found", key) end
    local now = GetServerTime()
    if lastClaim[key] and now - lastClaim[key] < CLAIM_COOLDOWN then
        ns:Print(L["You already claimed a kill on this player in the last 5 minutes."])
        return
    end
    lastClaim[key] = now
    return ns:RecordKill(entry.first, entry.surname, false, true)
end
