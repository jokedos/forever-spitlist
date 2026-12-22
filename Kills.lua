-- Spitlist: detects kills of spitlisted players without the combat log
-- (COMBAT_LOG_EVENT_UNFILTERED is unavailable to addons under Midnight rules).
--
-- Signals:
--   PARTY_KILL(attackerGUID, targetGUID)  -> killing blow by you or your pet
--   CHAT_MSG_COMBAT_HONOR_GAIN(text)      -> honorable-kill credit, victim name parsed from text
-- Both signals for the same victim are merged within a short window.

local _, ns = ...
local Util, Data = ns.Util, ns.Data

local Kills = {}
ns.Kills = Kills

local AGGREGATE_DELAY = 3   -- wait for the second signal before recording
local DUPLICATE_WINDOW = 10 -- ignore further signals for the same victim

local pending = {}   -- [victimKey] = { first, surname, kb }
local recent = {}    -- [victimKey] = GetTime() of last recorded kill

---------------------------------------------------------------------------
-- Honor-gain text parsing, built from the client's localized format strings.
---------------------------------------------------------------------------

--- Turns a printf-style global string into a Lua pattern whose first capture is the first %s.
function Kills.PatternFromFormat(fmt)
    local p = fmt:gsub("%%%d?%$?s", "\001"):gsub("%%%d?%$?d", "\002")
    p = p:gsub("([%%%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
    p = p:gsub("\001", "(.-)"):gsub("\002", "%%d+")
    return "^" .. p .. "$"
end

local honorPatterns = {}

local function buildHonorPatterns()
    local formats = {
        _G.COMBATLOG_HONORGAIN or "%s dies, honorable kill Rank: %s (Estimated Honor Points: %d)",
        _G.COMBATLOG_HONORGAIN_NO_RANK,
    }
    for _, fmt in ipairs(formats) do
        if type(fmt) == "string" then
            honorPatterns[#honorPatterns + 1] = Kills.PatternFromFormat(fmt)
        end
    end
end

function Kills.ParseHonorGain(text, patterns)
    for _, pattern in ipairs(patterns or honorPatterns) do
        local victim = text:match(pattern)
        if victim and victim ~= "" then return victim end
    end
end

---------------------------------------------------------------------------
-- Recording
---------------------------------------------------------------------------

local function finalize(key)
    local p = pending[key]
    pending[key] = nil
    if not p then return end
    local now = GetTime()
    if recent[key] and now - recent[key] < DUPLICATE_WINDOW then return end
    recent[key] = now
    ns:RecordKill(p.first, p.surname, p.kb, false)
end

function Kills:Signal(first, surname, killingBlow)
    if not Data.store or not first then return end
    if not Data:IsListed(first, surname) then return end
    local key = Util.CharacterKey(first, surname)
    if recent[key] and GetTime() - recent[key] < DUPLICATE_WINDOW then return end
    local p = pending[key]
    if p then
        p.kb = p.kb or killingBlow
        return
    end
    pending[key] = { first = first, surname = surname, kb = killingBlow }
    C_Timer.After(AGGREGATE_DELAY, function() finalize(key) end)
end

local function onPartyKill(_, attackerGUID, targetGUID)
    attackerGUID, targetGUID = ns.SafeString(attackerGUID), ns.SafeString(targetGUID)
    if not attackerGUID or not targetGUID or not targetGUID:find("^Player%-") then return end
    local mine = attackerGUID == ns.SafeString(UnitGUID("player"))
        or attackerGUID == ns.SafeString(UnitGUID("pet"))
    if not mine then return end
    -- like UnitName, the second name field holds the surname on Forever
    local _, _, _, _, _, name, second = GetPlayerInfoByGUID(targetGUID)
    name, second = ns.SafeString(name), ns.SafeString(second)
    if not name then return end
    local first, surname = Util.ParseCharacter(name)
    if not first then return end
    if not surname and second and Util.IsValidNamePart(second) then surname = Util.Capitalize(second) end
    Kills:Signal(first, surname, true)
end

local function onHonorGain(_, text)
    text = ns.SafeString(text)
    if not text then return end
    local victim = Kills.ParseHonorGain(text)
    if not victim then return end
    local first, surname = Util.ParseCharacter(victim)
    if first then Kills:Signal(first, surname, false) end
end

function Kills:Init()
    buildHonorPatterns()
    ns:RegisterEvent("PARTY_KILL", onPartyKill)
    ns:RegisterEvent("CHAT_MSG_COMBAT_HONOR_GAIN", onHonorGain)
end
