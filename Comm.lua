-- Spitlist: guild communication and sync.
--
-- Transport: AceComm-3.0 (splits messages > 255 bytes, paces them through
-- ChatThrottleLib). On top of that we keep an outbox that survives the
-- 12.x "AddOnMessageLockdown" result (dungeons, raids, encounters, PvP):
-- locked-out messages are re-sent once messaging is allowed again.
--
-- Messages (all tables, field `t` = type, `p` = protocol version):
--   HELLO   GUILD    { v, h }          login announcement with bucket digests
--   HI      WHISPER  { v, h }          "my data differs from yours" (sent after random jitter)
--   SYNCING GUILD    { peer }          "I'm syncing with <peer>": others cancel their pending HI
--   SYNC    WHISPER  { eb, kb, e, k, reply }  records in the differing buckets
--   ENTRY   GUILD    { e }             live add / update / remove
--   KILL    GUILD    { k }             live kill
-- See docs/ARCHITECTURE.md for the full description.

local _, ns = ...
local Util, Data, L = ns.Util, ns.Data, ns.L

local AceComm = LibStub("AceComm-3.0")
local AceSerializer = LibStub("AceSerializer-3.0")

local Comm = {}
ns.Comm = Comm
AceComm:Embed(Comm)

local MAX_INCOMING_BYTES = 400000
local MAX_RECORDS_PER_SYNC = 5000
local HELLO_MIN_INTERVAL = 30
local SYNC_SESSION_TIMEOUT = 60
local RETRY_DELAY = 15
local MAX_TRIES = 8

local LOCKDOWN_RESULT = (Enum.SendAddonMessageResult and Enum.SendAddonMessageResult.AddOnMessageLockdown) or 11

---------------------------------------------------------------------------
-- Encoding: AceSerializer, optionally compressed with the client's native codec.
-- First byte tells the receiver the format: "S" = serialized, "Z" = deflate+base64.
---------------------------------------------------------------------------

local Enc = C_EncodingUtil
local canCompress = Enc and Enc.CompressString and Enc.DecompressString
    and Enc.EncodeBase64 and Enc.DecodeBase64 and true or false

local function encode(msg)
    local s = AceSerializer:Serialize(msg)
    if canCompress and #s > 200 then
        local ok, z = pcall(Enc.CompressString, s)
        if ok and type(z) == "string" then
            local ok2, b64 = pcall(Enc.EncodeBase64, z)
            if ok2 and type(b64) == "string" and #b64 < #s then
                return "Z" .. b64
            end
        end
    end
    return "S" .. s
end

local function decode(text)
    local kind, body = text:sub(1, 1), text:sub(2)
    if kind == "Z" then
        if not canCompress then return nil end
        local ok, z = pcall(Enc.DecodeBase64, body)
        if not ok or type(z) ~= "string" then return nil end
        local ok2, s = pcall(Enc.DecompressString, z)
        if not ok2 or type(s) ~= "string" or #s > MAX_INCOMING_BYTES then return nil end
        body = s
    elseif kind ~= "S" then
        return nil
    end
    local ok, msg = AceSerializer:Deserialize(body)
    if ok and type(msg) == "table" and type(msg.t) == "string" then
        return msg
    end
end

---------------------------------------------------------------------------
-- Outbox
---------------------------------------------------------------------------

local outbox = {}
local retryTimer

local function inMessagingLockdown()
    local fn = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
    if fn then
        local ok, locked = pcall(fn)
        if ok and locked == true then return true end
    end
    return false
end

local function scheduleRetry()
    if retryTimer or #outbox == 0 then return end
    retryTimer = C_Timer.NewTimer(RETRY_DELAY, function()
        retryTimer = nil
        Comm:Flush()
    end)
end

local function onChunkSent(item, _, _, result)
    if result == LOCKDOWN_RESULT and not item.requeued then
        item.requeued = true
        if item.tries < MAX_TRIES then
            outbox[#outbox + 1] = item
            scheduleRetry()
        end
    end
end

function Comm:Flush()
    if #outbox == 0 then return end
    if inMessagingLockdown() then
        scheduleRetry()
        return
    end
    local queue = outbox
    outbox = {}
    for _, item in ipairs(queue) do
        if item.dist ~= "GUILD" or IsInGuild() then
            item.tries = item.tries + 1
            item.requeued = false
            self:SendCommMessage(ns.PREFIX, item.text, item.dist, item.target, item.prio, onChunkSent, item)
        end
    end
end

function Comm:Send(msg, dist, target, prio)
    if dist == "GUILD" and not IsInGuild() then return end
    msg.p = ns.PROTOCOL
    outbox[#outbox + 1] = { text = encode(msg), dist = dist, target = target, prio = prio or "NORMAL", tries = 0 }
    self:Flush()
end

---------------------------------------------------------------------------
-- Public senders
---------------------------------------------------------------------------

local lastHello = 0

function Comm:SendHello(force)
    if not ns.guildKey or not Data.store then return end
    local now = GetTime()
    if not force and now - lastHello < HELLO_MIN_INTERVAL then return end
    lastHello = now
    self:Send({ t = "HELLO", v = ns.version, h = Data:BucketHashes() }, "GUILD")
end

function Comm:BroadcastEntry(entry)
    if ns.guildKey then self:Send({ t = "ENTRY", e = entry }, "GUILD", nil, "ALERT") end
end

function Comm:BroadcastKill(kill)
    if ns.guildKey then self:Send({ t = "KILL", k = kill }, "GUILD", nil, "ALERT") end
end

---------------------------------------------------------------------------
-- Version notices
---------------------------------------------------------------------------

local versionNoticeShown, protocolNoticeShown, oldProtocolNoticeShown = false, false, false

local function checkVersion(msg, from)
    if not versionNoticeShown and type(msg.v) == "string" and Util.CompareVersions(msg.v, ns.version) == 1 then
        versionNoticeShown = true
        local where = ns.RELEASES_URL and (" " .. ns.RELEASES_URL) or ""
        ns:Print(string.format(L["A newer version (%s) is available (seen from %s).%s"],
            Util.SanitizeText(msg.v, 20), Util.ShortName(from), where))
    end
end

---------------------------------------------------------------------------
-- Sync
---------------------------------------------------------------------------

local pendingHi = {}       -- [peerKey] = timer (our scheduled HI replies to someone's HELLO)
local session              -- our active sync { peer, started }

local function mergeRecords(entries, kills, source)
    local now = GetServerTime()
    local changedEntries, newKills = 0, 0
    if type(entries) == "table" then
        for i = 1, math.min(#entries, MAX_RECORDS_PER_SYNC) do
            local kind = Data:MergeEntry(entries[i], now)
            if kind and kind ~= "noop" then changedEntries = changedEntries + 1 end
        end
    end
    if type(kills) == "table" then
        for i = 1, math.min(#kills, MAX_RECORDS_PER_SYNC) do
            local kind = Data:MergeKill(kills[i], now)
            if kind then newKills = newKills + 1 end
        end
    end
    if changedEntries > 0 then ns:Fire("ENTRIES_CHANGED") end
    if newKills > 0 then ns:Fire("KILLS_CHANGED") end
    if changedEntries + newKills > 0 then
        ns.Notify:SyncSummary(changedEntries, newKills, source)
    end
end

local handlers = {}

-- Handlers get (msg, from, raw): `from` is the sender's parsed display name, used for
-- identity checks; `raw` is the exact sender string from the client, used as the
-- whisper target so replies reach guild mates on any backend realm.

function handlers.HELLO(msg, from, raw)
    checkVersion(msg, from)
    if not Data.IsValidHashes(msg.h) then return end
    local eDiff, kDiff = Data.DiffBuckets(Data:BucketHashes(), msg.h)
    if #eDiff + #kDiff == 0 then return end
    local key = Util.KeyFromText(from)
    if pendingHi[key] then pendingHi[key]:Cancel() end
    -- random jitter so the whole guild doesn't answer at once; the first answer wins
    pendingHi[key] = C_Timer.NewTimer(1 + math.random() * 5, function()
        pendingHi[key] = nil
        Comm:Send({ t = "HI", v = ns.version, h = Data:BucketHashes() }, "WHISPER", raw)
    end)
end

function handlers.SYNCING(_, from)
    local key = Util.KeyFromText(from)
    if pendingHi[key] then
        pendingHi[key]:Cancel()
        pendingHi[key] = nil
    end
end

function handlers.HI(msg, from, raw)
    checkVersion(msg, from)
    if not Data.IsValidHashes(msg.h) then return end
    if session and GetTime() - session.started < SYNC_SESSION_TIMEOUT then return end
    local eDiff, kDiff = Data.DiffBuckets(Data:BucketHashes(), msg.h)
    if #eDiff + #kDiff == 0 then return end
    session = { peer = from, started = GetTime() }
    Comm:Send({ t = "SYNCING", peer = from }, "GUILD")
    local entries, kills = Data:RecordsInBuckets(eDiff, kDiff)
    Comm:Send({ t = "SYNC", eb = eDiff, kb = kDiff, e = entries, k = kills, reply = true }, "WHISPER", raw, "BULK")
end

function handlers.SYNC(msg, from, raw)
    if not Data.IsValidBucketList(msg.eb) or not Data.IsValidBucketList(msg.kb) then return end
    if msg.reply then
        -- answer with our side of the same buckets before merging theirs
        local entries, kills = Data:RecordsInBuckets(msg.eb, msg.kb)
        Comm:Send({ t = "SYNC", eb = msg.eb, kb = msg.kb, e = entries, k = kills, reply = false }, "WHISPER", raw, "BULK")
    elseif session and Util.SameCharacter(session.peer, from) then
        session = nil
    end
    mergeRecords(msg.e, msg.k, from)
end

function handlers.ENTRY(msg, from)
    local rec = msg.e
    if type(rec) ~= "table" or not Util.SameCharacter(rec.updatedBy, from) then return end -- no impersonation
    local before = Data.store.entries[rec.key]
    local kind, stored = Data:MergeEntry(rec, GetServerTime())
    if kind and kind ~= "noop" then
        ns:Fire("ENTRIES_CHANGED")
        ns.Notify:EntryChanged(kind, stored, from, before)
    end
end

function handlers.KILL(msg, from)
    local rec = msg.k
    if type(rec) ~= "table" or not Util.SameCharacter(rec.killer, from) then return end
    local kind, stored = Data:MergeKill(rec, GetServerTime())
    if kind then
        ns:Fire("KILLS_CHANGED")
        if kind == "new" then ns.Notify:Kill(stored, false) end
    end
end

---------------------------------------------------------------------------
-- Receiving
---------------------------------------------------------------------------

function Comm:OnCommReceived(prefix, text, dist, sender)
    if prefix ~= ns.PREFIX or not Data.store or not ns.guildKey then return end
    if ns.IsSecret(text) or ns.IsSecret(sender) then return end
    if type(text) ~= "string" or type(sender) ~= "string" or #text > MAX_INCOMING_BYTES then return end
    if dist ~= "GUILD" and dist ~= "WHISPER" then return end

    local first, surname = Util.ParseCharacter(sender)
    if not first or not ns.playerFull then return end
    local from = Util.DisplayName(first, surname)
    if Util.SameCharacter(from, ns.playerFull) then return end -- our own guild message echoed back
    if dist == "WHISPER" and not ns.Permissions:IsGuildMember(from) then return end

    local msg = decode(text)
    if not msg or type(msg.p) ~= "number" then return end
    ns:Debug("addon message %s via %s from raw sender %q", tostring(msg.t), dist, sender)
    if msg.p < ns.MIN_PROTOCOL then
        if not oldProtocolNoticeShown then
            oldProtocolNoticeShown = true
            ns:Print(string.format(L["%s uses an outdated Spitlist version. Ask them to update."], from))
        end
        return
    end
    if msg.p > ns.PROTOCOL then
        if not protocolNoticeShown then
            protocolNoticeShown = true
            ns:Print(L["A guild mate uses a newer, incompatible Spitlist version. Please update."])
        end
        return
    end
    local handler = handlers[msg.t]
    if handler then handler(msg, from, sender) end
end

function Comm:Init()
    self:RegisterComm(ns.PREFIX)
    local flush = function() Comm:Flush() end
    ns:RegisterEvent("PLAYER_REGEN_ENABLED", flush)
    ns:RegisterEvent("PLAYER_ENTERING_WORLD", flush)
    ns:RegisterEvent("ZONE_CHANGED_NEW_AREA", flush)
end
