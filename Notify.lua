-- Spitlist: everything that talks to the player: chat lines, sounds, and the
-- group / whisper / invite warnings.

local _, ns = ...
local Util, Data, L, Theme = ns.Util, ns.Data, ns.L, ns.Theme

local Notify = {}
ns.Notify = Notify

local format = string.format

local function playSound(kitName)
    local kit = SOUNDKIT and SOUNDKIT[kitName]
    if kit then PlaySound(kit) end
end

--- Short name, colored by class when known (gold otherwise).
function Notify.ColoredName(full, class)
    local name = Util.ShortName(full)
    local color = class and C_ClassColor and C_ClassColor.GetClassColor(class)
    return color and color:WrapTextInColorCode(name) or ("|cffffd100" .. name .. "|r")
end

--- Clickable, class-colored player link: |Hplayer:Name-Realm|h[Name]|h
function Notify.PlayerLink(full, class)
    return "|Hplayer:" .. full .. "|h[" .. Notify.ColoredName(full, class) .. "]|h"
end

local function entryLink(entry)
    return Notify.PlayerLink(Util.FullName(entry.name, entry.realm), entry.class)
end

local function quote(reason)
    return ns:Settings().showReason and (": " .. Theme.Color("belly", "\"" .. reason .. "\"")) or ""
end

--- A guild mate changed the list (live message).
function Notify:EntryChanged(kind, entry, actor)
    if not ns:Settings().notify then return end
    local who = Notify.PlayerLink(actor)
    if kind == "added" then
        ns:Print(format(L["%s spat %s onto the Spitlist%s"], who, entryLink(entry), quote(entry.reason)))
        if ns:Settings().notifySound then playSound("TELL_MESSAGE") end
    elseif kind == "updated" then
        ns:Print(format(L["%s updated the reason for %s%s"], who, entryLink(entry), quote(entry.reason)))
    elseif kind == "removed" then
        ns:Print(format(L["%s removed %s from the Spitlist."], who, entryLink(entry)))
    end
end

function Notify:SyncSummary(entries, kills, peer)
    if not ns:Settings().notify then return end
    ns:Print(format(L["Synced %d list changes and %d kills from %s."], entries, kills, Util.ShortName(peer)))
end

function Notify:Kill(kill, isMine)
    if not ns:Settings().killNotify then return end
    local total = Data:KillTotalFor(kill.killer)
    local victim = Notify.PlayerLink(kill.victimName)
    if isMine then
        ns:Print(format(L["Splat! You squashed %s. Your spittables: %d"], victim, total))
    else
        ns:Print(format(L["Splat! %s squashed %s (%s: %d spittables)"],
            Notify.PlayerLink(kill.killer), victim, Util.ShortName(kill.killer), total))
    end
end

---------------------------------------------------------------------------
-- Warnings
---------------------------------------------------------------------------

local function bigWarning(text)
    ns:Print(Theme.Color("tongue", text))
    if RaidNotice_AddMessage and RaidWarningFrame and ChatTypeInfo and ChatTypeInfo.RAID_WARNING then
        RaidNotice_AddMessage(RaidWarningFrame, text, ChatTypeInfo.RAID_WARNING)
    end
    playSound("RAID_WARNING")
end

local warnedInGroup = {}

function Notify:ScanGroup()
    if not Data.store or not ns:Settings().groupWarn then return end
    if not IsInGroup() then
        warnedInGroup = {}
        return
    end
    local raid = IsInRaid()
    local prefix = raid and "raid" or "party"
    local count = raid and GetNumGroupMembers() or GetNumSubgroupMembers()
    for i = 1, count do
        local name, realm = UnitName(prefix .. i)
        name, realm = ns.SafeString(name), ns.SafeString(realm)
        if name then
            local entry = Data:IsListed(name, Util.NormalizeRealm(realm) or ns.playerRealm)
            if entry and not warnedInGroup[entry.key] then
                warnedInGroup[entry.key] = true
                bigWarning(format(L["Toad alert! Spitlisted player in your group: %s (%s)"], entry.name, entry.reason))
            end
        end
    end
end

local lastContactWarning = {}
local CONTACT_WARN_INTERVAL = 60

local function warnContact(sender, template)
    if not Data.store or not ns:Settings().whisperWarn then return end
    sender = ns.SafeString(sender)
    if not sender then return end
    local name, realm = Util.SplitFullName(sender, ns.playerRealm)
    local entry = name and realm and Data:IsListed(name, realm)
    if not entry then return end
    local now = GetTime()
    if lastContactWarning[entry.key] and now - lastContactWarning[entry.key] < CONTACT_WARN_INTERVAL then return end
    lastContactWarning[entry.key] = now
    ns:Print(Theme.Color("tongue", format(template, entry.name, entry.reason)))
end

--- "Frog of the day": the member with the most spittable kills in the last 24 hours.
function Notify:DailyChampion()
    if not Data.store or not ns:Settings().dailyChampion then return end
    local now = GetServerTime()
    local champ = Data:Scoreboard(now - 24 * 60 * 60)[1]
    if champ then
        local plural = champ.kills == 1 and L["spittable"] or L["spittables"]
        if Util.SameName(champ.killer, ns.playerFull) then
            ns:Print(Theme.Color("lily", format(L["You are the Frog of the Day! %d %s squashed in the last 24 hours. Ribbit!"],
                champ.kills, plural)))
        else
            ns:Print(format(L["Frog of the Day: %s with %s in the last 24 hours. Ribbit!"],
                Notify.PlayerLink(champ.killer), Theme.Color("lily", champ.kills .. " " .. plural)))
        end
        return
    end
    local allTime = Data:Scoreboard()[1]
    if allTime then
        ns:Print(format(L["The pond was quiet: no spittables squashed in the last 24 hours. Reigning champion: %s (%d)."],
            Notify.PlayerLink(allTime.killer), allTime.kills))
    end
end

function Notify:Init()
    ns:RegisterEvent("GROUP_ROSTER_UPDATE", function() Notify:ScanGroup() end)
    ns:RegisterEvent("CHAT_MSG_WHISPER", function(_, _, sender)
        warnContact(sender, L["Whisper from a spitlisted player: %s (%s)"])
    end)
    ns:RegisterEvent("PARTY_INVITE_REQUEST", function(_, sender)
        warnContact(sender, L["Group invite from a spitlisted player: %s (%s)"])
    end)
end
