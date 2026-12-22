-- Spitlist: user-level actions. UI, menus, dialogs and slash commands call
-- these; they update the data, broadcast to the guild and give feedback.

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

--- Your own realm, looked up again if it wasn't available at login.
function ns:GetPlayerRealm()
    if not ns.playerRealm then
        local realm = ns.SafeString(GetNormalizedRealmName()) or ns.SafeString(GetRealmName())
        ns.playerRealm = Util.NormalizeRealm(realm)
        if ns.playerRealm and not ns.playerFull then
            local name = ns.SafeString(UnitName("player"))
            if name then
                ns.playerFull = Util.FullName(name, ns.playerRealm)
                ns.playerKey = Util.Key(name, ns.playerRealm)
            end
        end
    end
    return ns.playerRealm
end

--- Accepts "Name", "Name-Realm" (typed or pasted) or separate parts; returns name, realm or nil.
function ns:ResolveName(nameOrFull, realm)
    if realm then
        return Util.Capitalize(Util.CleanNameInput(nameOrFull)), Util.NormalizeRealm(realm)
    end
    return Util.SplitFullName(Util.CleanNameInput(nameOrFull), ns:GetPlayerRealm())
end

function ns:AddPlayer(name, realm, reason, class)
    if not ready() then return end
    local entry, err = Data:Add(name, realm, reason, ns.playerFull, GetServerTime(), class)
    if not entry then return fail(err, name) end
    ns.Comm:BroadcastEntry(entry)
    ns:Fire("ENTRIES_CHANGED")
    ns:Print(format(L["Added %s to the Spitlist."], ns.Notify.PlayerLink(Util.FullName(entry.name, entry.realm), entry.class)))
    return entry
end

function ns:EditReason(key, reason)
    if not ready() then return end
    local current = Data:GetEntry(key)
    local entry, err = Data:UpdateReason(key, reason, ns.playerFull, GetServerTime())
    if not entry then return fail(err, current and current.name or key) end
    ns.Comm:BroadcastEntry(entry)
    ns:Fire("ENTRIES_CHANGED")
    ns:Print(format(L["Updated the reason for %s."], entry.name))
    return entry
end

function ns:RemovePlayer(key)
    if not ready() then return end
    local current = Data:GetEntry(key)
    local entry, err = Data:Remove(key, ns.playerFull, GetServerTime())
    if not entry then return fail(err, current and current.name or key) end
    ns.Comm:BroadcastEntry(entry)
    ns:Fire("ENTRIES_CHANGED")
    ns:Print(format(L["Removed %s from the Spitlist."], entry.name))
    return entry
end

--- Records a kill by the local player. Called by Kills.lua (detected) or by a manual claim.
function ns:RecordKill(name, realm, killingBlow, claimed)
    if not Data.store or not Data:IsListed(name, realm) then return end
    local zone = ns.SafeString(GetRealZoneText and GetRealZoneText())
    local kill = Data.BuildKill(ns.playerFull, name, realm, GetServerTime(), killingBlow, claimed, zone)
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
    return ns:RecordKill(entry.name, entry.realm, false, true)
end
