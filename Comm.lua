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
--   PING    GUILD    { v }             /spitlist ping: "who runs Spitlist?"
--   PONG    WHISPER  { v, seen, raw }  answer to PING: version and how the sender's name arrived
-- See docs/ARCHITECTURE.md for the full description.
--
-- WoW: Forever notes (see docs/ARCHITECTURE.md -> Player identity):
--   * incoming sender names carry a backend-realm suffix ("First Last-ClassicBetaPvP2"),
--   * the server REFUSES whispers addressed to "First Last-Realm"; whispers must go to
--     the bare "First Last". So whisper targets are always our parsed display name.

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
local COMPRESS_MIN_BYTES = 1000 -- only big catch-up syncs are compressed; everyday messages stay plain
local PING_WINDOW = 10

local Result = Enum.SendAddonMessageResult or {}
local LOCKDOWN_RESULT = Result.AddOnMessageLockdown or 11
local RESULT_NAMES = {}
for name, code in pairs(Result) do RESULT_NAMES[code] = name end

local function log(...) ns:Debug(...) end

---------------------------------------------------------------------------
-- Encoding: AceSerializer, optionally compressed with the client's native codec.
-- First byte tells the receiver the format: "S" = serialized, "Z" = deflate+base64.
-- Compression is only used if a round trip works on this client (checked at load).
---------------------------------------------------------------------------

local Enc = C_EncodingUtil
local DEFLATE = Enum.CompressionMethod and Enum.CompressionMethod.Deflate
local hasCodec = Enc and Enc.CompressString and Enc.DecompressString
    and Enc.EncodeBase64 and Enc.DecodeBase64 and true or false

local function compress(s)
    local ok, z = pcall(Enc.CompressString, s, DEFLATE)
    if not ok or type(z) ~= "string" then return nil end
    local ok2, b64 = pcall(Enc.EncodeBase64, z)
    if ok2 and type(b64) == "string" then return b64 end
end

local function decompress(b64)
    local ok, z = pcall(Enc.DecodeBase64, b64)
    if not ok or type(z) ~= "string" then return nil, "base64 decode failed" end
    local ok2, s = pcall(Enc.DecompressString, z, DEFLATE)
    if not ok2 or type(s) ~= "string" then return nil, "decompress failed" end
    if #s > MAX_INCOMING_BYTES then return nil, "decompressed message too large" end
    return s
end

local canCompress = false
if hasCodec then
    local sample = string.rep("Spitlist round-trip self-test ", 20)
    local packed = compress(sample)
    canCompress = packed ~= nil and decompress(packed) == sample
end
Comm.canCompress = canCompress

local function encode(msg)
    local s = AceSerializer:Serialize(msg)
    if canCompress and #s >= COMPRESS_MIN_BYTES then
        local b64 = compress(s)
        if b64 and #b64 < #s then return "Z" .. b64 end
    end
    return "S" .. s
end

--- Returns the message table, or nil and the reason it couldn't be read.
local function decode(text)
    local kind, body = text:sub(1, 1), text:sub(2)
    if kind == "Z" then
        if not hasCodec then return nil, "compressed, but this client has no C_EncodingUtil" end
        local s, why = decompress(body)
        if not s then return nil, why end
        body = s
    elseif kind ~= "S" then
        return nil, "unknown format byte " .. string.format("%q", kind)
    end
    local ok, msg = AceSerializer:Deserialize(body)
    if not ok then return nil, "deserialize failed" end
    if type(msg) ~= "table" or type(msg.t) ~= "string" then return nil, "not a Spitlist message" end
    return msg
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

local function describeTarget(item)
    return item.target and (item.dist .. " to " .. item.target) or item.dist
end

local function onChunkSent(item, sent, total, result)
    -- log the first chunk's result and any failure
    if ns.debug and (sent == total or result ~= Result.Success) and not item.logged then
        item.logged = true
        log("sent %s via %s: %d bytes, result %s", item.kind, describeTarget(item), total,
            tostring(RESULT_NAMES[result] or result))
    end
    if result == LOCKDOWN_RESULT and not item.requeued then
        item.requeued = true
        if item.tries < MAX_TRIES then
            outbox[#outbox + 1] = item
            scheduleRetry()
            log("%s locked down by the game; will retry", item.kind)
        end
    end
end

function Comm:Flush()
    if #outbox == 0 then return end
    if inMessagingLockdown() then
        log("messaging lockdown: %d message(s) waiting", #outbox)
        scheduleRetry()
        return
    end
    local queue = outbox
    outbox = {}
    for _, item in ipairs(queue) do
        if item.dist ~= "GUILD" or IsInGuild() then
            item.tries = item.tries + 1
            item.requeued, item.logged = false, false
            self:SendCommMessage(ns.PREFIX, item.text, item.dist, item.target, item.prio, onChunkSent, item)
        end
    end
end

function Comm:Send(msg, dist, target, prio)
    if dist == "GUILD" and not IsInGuild() then return log("not sending %s: not in a guild", msg.t) end
    msg.p = ns.PROTOCOL
    outbox[#outbox + 1] = {
        kind = msg.t, text = encode(msg), dist = dist, target = target, prio = prio or "NORMAL", tries = 0,
    }
    self:Flush()
end

--- Whisper a guild mate. `to` is a parsed display name ("First Last"): the Forever
--- server refuses whispers to "First Last-Realm".
function Comm:Whisper(msg, to, prio)
    self:Send(msg, "WHISPER", to, prio)
end

function Comm:PendingCount()
    return #outbox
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

local pingReplies

function Comm:Ping()
    if not ns.guildKey then return ns:Print(L["You need to be in a guild to ping."]) end
    pingReplies = {}
    self:Send({ t = "PING", v = ns.version }, "GUILD", nil, "ALERT")
    ns:Print(string.format(L["Pinged the guild; listing replies for %d seconds…"], PING_WINDOW))
    C_Timer.After(PING_WINDOW, function()
        local count = pingReplies and #pingReplies or 0
        pingReplies = nil
        if count == 0 then
            ns:Print(L["No replies. Either nobody else online runs Spitlist 1.0.1+, or messages aren't getting through "
                .. "(ask a guild mate to run /spitlist debug and watch for a PING line)."])
        else
            ns:Print(string.format(L["%d guild mate(s) answered."], count))
        end
    end)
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
    local rejected = {}
    if type(entries) == "table" then
        for i = 1, math.min(#entries, MAX_RECORDS_PER_SYNC) do
            local kind, why = Data:MergeEntry(entries[i], now)
            if kind and kind ~= "noop" then
                changedEntries = changedEntries + 1
            elseif not kind and why ~= "stale" then
                rejected[why] = (rejected[why] or 0) + 1
            end
        end
    end
    if type(kills) == "table" then
        for i = 1, math.min(#kills, MAX_RECORDS_PER_SYNC) do
            local kind, why = Data:MergeKill(kills[i], now)
            if kind then
                newKills = newKills + 1
            elseif why ~= "known" then
                rejected["kill " .. tostring(why)] = (rejected["kill " .. tostring(why)] or 0) + 1
            end
        end
    end
    for why, n in pairs(rejected) do log("sync from %s: %d record(s) rejected (%s)", source, n, tostring(why)) end
    if changedEntries > 0 then ns:Fire("ENTRIES_CHANGED") end
    if newKills > 0 then ns:Fire("KILLS_CHANGED") end
    if changedEntries + newKills > 0 then
        ns.Notify:SyncSummary(changedEntries, newKills, source)
    else
        log("sync with %s: nothing new", source)
    end
end

local handlers = {}

-- Handlers get (msg, from, raw): `from` is the sender's parsed display name ("First Last"),
-- used for identity checks AND as whisper target; `raw` is the client's sender string,
-- only used for logging.

function handlers.HELLO(msg, from)
    checkVersion(msg, from)
    if not Data.IsValidHashes(msg.h) then return log("HELLO from %s: invalid digests", from) end
    local eDiff, kDiff = Data.DiffBuckets(Data:BucketHashes(), msg.h)
    if #eDiff + #kDiff == 0 then return log("HELLO from %s: same data, nothing to do", from) end
    local key = Util.KeyFromText(from)
    if pendingHi[key] then pendingHi[key]:Cancel() end
    log("HELLO from %s: data differs (%d entry / %d kill buckets), answering soon", from, #eDiff, #kDiff)
    -- random jitter so the whole guild doesn't answer at once; the first answer wins
    pendingHi[key] = C_Timer.NewTimer(1 + math.random() * 5, function()
        pendingHi[key] = nil
        Comm:Whisper({ t = "HI", v = ns.version, h = Data:BucketHashes() }, from)
    end)
end

function handlers.SYNCING(msg, from)
    local key = Util.KeyFromText(from)
    if pendingHi[key] then
        pendingHi[key]:Cancel()
        pendingHi[key] = nil
        log("%s is already syncing with %s; cancelled our answer", from, tostring(msg.peer))
    end
end

function handlers.HI(msg, from)
    checkVersion(msg, from)
    if not Data.IsValidHashes(msg.h) then return log("HI from %s: invalid digests", from) end
    if session and GetTime() - session.started < SYNC_SESSION_TIMEOUT then
        return log("HI from %s ignored: already syncing with %s", from, session.peer)
    end
    local eDiff, kDiff = Data.DiffBuckets(Data:BucketHashes(), msg.h)
    if #eDiff + #kDiff == 0 then return log("HI from %s: data already equal", from) end
    session = { peer = from, started = GetTime() }
    Comm:Send({ t = "SYNCING", peer = from }, "GUILD")
    local entries, kills = Data:RecordsInBuckets(eDiff, kDiff)
    log("syncing with %s: sending %d entries, %d kills", from, #entries, #kills)
    Comm:Whisper({ t = "SYNC", eb = eDiff, kb = kDiff, e = entries, k = kills, reply = true }, from, "BULK")
end

function handlers.SYNC(msg, from)
    if not Data.IsValidBucketList(msg.eb) or not Data.IsValidBucketList(msg.kb) then
        return log("SYNC from %s: invalid bucket lists", from)
    end
    if msg.reply then
        -- answer with our side of the same buckets before merging theirs
        local entries, kills = Data:RecordsInBuckets(msg.eb, msg.kb)
        log("SYNC from %s: answering with %d entries, %d kills", from, #entries, #kills)
        Comm:Whisper({ t = "SYNC", eb = msg.eb, kb = msg.kb, e = entries, k = kills, reply = false }, from, "BULK")
    elseif session and Util.SameCharacter(session.peer, from) then
        session = nil
    end
    mergeRecords(msg.e, msg.k, from)
end

function handlers.ENTRY(msg, from)
    local rec = msg.e
    if type(rec) ~= "table" then return log("ENTRY from %s: no record", from) end
    if not Util.SameCharacter(rec.updatedBy, from) then -- no impersonation
        return log("ENTRY from %s ignored: written by %s", from, tostring(rec.updatedBy))
    end
    local before = Data.store.entries[rec.key]
    local kind, stored = Data:MergeEntry(rec, GetServerTime())
    if not kind then return log("ENTRY from %s rejected: %s", from, tostring(stored)) end
    if kind ~= "noop" then
        ns:Fire("ENTRIES_CHANGED")
        ns.Notify:EntryChanged(kind, stored, from, before)
    end
end

function handlers.KILL(msg, from)
    local rec = msg.k
    if type(rec) ~= "table" or not Util.SameCharacter(rec.killer, from) then
        return log("KILL from %s ignored: killer is %s", from, tostring(type(rec) == "table" and rec.killer))
    end
    local kind, stored = Data:MergeKill(rec, GetServerTime())
    if not kind then return log("KILL from %s not merged: %s", from, tostring(stored)) end
    ns:Fire("KILLS_CHANGED")
    if kind == "new" then ns.Notify:Kill(stored, false) end
end

function handlers.PING(_, from, raw)
    -- tell the pinger which version we run and how their name reached us
    Comm:Whisper({ t = "PONG", v = ns.version, seen = from, raw = raw }, from, "ALERT")
end

function handlers.PONG(msg, from)
    if not pingReplies then return end
    pingReplies[#pingReplies + 1] = from
    ns:Print(string.format(L["  %s runs Spitlist %s (your name reached them as %q, raw %q)"],
        from, Util.SanitizeText(msg.v, 20), Util.SanitizeText(msg.seen, 40), Util.SanitizeText(msg.raw, 60)))
end

---------------------------------------------------------------------------
-- Receiving
---------------------------------------------------------------------------

function Comm:OnCommReceived(prefix, text, dist, sender)
    if prefix ~= ns.PREFIX then return end
    if ns.IsSecret(text) or ns.IsSecret(sender) then return log("dropped a message: secret sender/text") end
    if type(text) ~= "string" or type(sender) ~= "string" then return end
    if not Data.store or not ns.guildKey or not ns.playerFull then
        return log("dropped message from %q: addon not ready (guild/list/identity not loaded)", sender)
    end
    if #text > MAX_INCOMING_BYTES then return log("dropped message from %q: too large", sender) end
    if dist ~= "GUILD" and dist ~= "WHISPER" then return log("dropped message from %q via %s", sender, dist) end

    local first, surname = Util.ParseCharacter(sender)
    if not first then return log("dropped message: can't read sender name %q", sender) end
    local from = Util.DisplayName(first, surname)
    if Util.SameCharacter(from, ns.playerFull) then return end -- our own guild message echoed back
    if dist == "WHISPER" and not ns.Permissions:AcceptsWhisperFrom(from) then
        return log("dropped whisper from %q: not found in the guild roster", sender)
    end

    local msg, why = decode(text)
    if not msg then return log("dropped message from %q: %s", sender, tostring(why)) end
    if type(msg.p) ~= "number" then return log("dropped message from %q: no protocol version", sender) end
    log("got %s via %s from %q (read as %s)", msg.t, dist, sender, from)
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
    if handler then
        handler(msg, from, sender)
    else
        log("unknown message type %q from %s (newer version?)", msg.t, from)
    end
end

function Comm:Init()
    self:RegisterComm(ns.PREFIX)
    local flush = function() Comm:Flush() end
    ns:RegisterEvent("PLAYER_REGEN_ENABLED", flush)
    ns:RegisterEvent("PLAYER_ENTERING_WORLD", flush)
    ns:RegisterEvent("ZONE_CHANGED_NEW_AREA", flush)
end
