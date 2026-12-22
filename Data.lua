-- Spitlist: the data model. Pure Lua (no WoW API calls): time, actor and
-- permission checks are passed in, so all of this is unit-tested in tests/.
--
-- store = {
--   entries = { [key] = entry },   -- key = Util.CharacterKey(first, surname); deleted entries stay as tombstones
--   kills   = { [id]  = kill  },   -- append-only kill log
-- }

local _, ns = ...
local Util = ns.Util

local Data = {}
ns.Data = Data

local pairs, ipairs, type, next = pairs, ipairs, type, next
local tsort, strlower = table.sort, Util.Lower

Data.BUCKETS = 16
Data.FUTURE_TOLERANCE = 300 -- seconds a peer's clock may run ahead of ours
Data.MAX_ZONE_CHARS = 64

-- permission hook: function(actorFullName, existingEntry) -> boolean
Data.canModify = function() return true end

function Data.NewStore()
    return { entries = {}, kills = {} }
end

function Data:SetStore(store)
    store.entries = store.entries or {}
    store.kills = store.kills or {}
    self.store = store
end

function Data:SetPermissionCheck(fn)
    self.canModify = fn
end

---------------------------------------------------------------------------
-- Reading
---------------------------------------------------------------------------

function Data:GetEntry(key)
    local e = self.store and self.store.entries[key]
    if e and not e.deleted then
        return e
    end
end

--- Exact match on first name + surname (no surname = only characters without one).
function Data:IsListed(first, surname)
    if not self.store or not first then return nil end
    return self:GetEntry(Util.CharacterKey(first, surname))
end

--- Alive entries as an array (unsorted).
function Data:List()
    local list = {}
    if not self.store then return list end
    for _, e in pairs(self.store.entries) do
        if not e.deleted then
            list[#list + 1] = e
        end
    end
    return list
end

function Data:Count()
    return #self:List()
end

---------------------------------------------------------------------------
-- Validation of anything that comes from a peer (never trust the wire)
---------------------------------------------------------------------------

local function isTimestamp(v, now)
    return type(v) == "number" and v > 0 and v <= now + Data.FUTURE_TOLERANCE
end

--- Returns a clean copy of `rec`, or nil if it is malformed.
function Data.ValidateEntry(rec, now)
    if type(rec) ~= "table" then return nil end
    local first, surname = rec.first, rec.surname
    if not Util.IsValidNamePart(first) then return nil end
    if surname ~= nil and not Util.IsValidNamePart(surname) then return nil end
    if rec.key ~= Util.CharacterKey(first, surname) then return nil end
    if not Util.IsValidCharacter(rec.addedBy) or not Util.IsValidCharacter(rec.updatedBy) then return nil end
    if not isTimestamp(rec.addedAt, now) or not isTimestamp(rec.updatedAt, now) then return nil end
    if rec.updatedAt < rec.addedAt then return nil end
    if rec.class ~= nil and (type(rec.class) ~= "string" or #rec.class > 20 or not rec.class:match("^[A-Z]+$")) then
        return nil
    end
    if rec.deleted ~= nil and type(rec.deleted) ~= "boolean" then return nil end
    local reason = Util.SanitizeText(rec.reason, Util.MAX_REASON_CHARS)
    if reason == "" and not rec.deleted then return nil end

    return {
        key = rec.key, first = first, surname = surname, class = rec.class,
        reason = reason,
        addedBy = rec.addedBy, addedAt = rec.addedAt,
        updatedBy = rec.updatedBy, updatedAt = rec.updatedAt,
        deleted = rec.deleted == true,
    }
end

function Data.ValidateKill(rec, now)
    if type(rec) ~= "table" then return nil end
    if not Util.IsValidCharacter(rec.killer) or not Util.IsValidCharacter(rec.victimName) then return nil end
    if not isTimestamp(rec.at, now) then return nil end
    local victim = Util.KeyFromText(rec.victimName)
    if rec.victim ~= victim then return nil end
    if rec.id ~= Util.KillId(rec.killer, rec.at, victim) then return nil end
    if rec.kb ~= nil and type(rec.kb) ~= "boolean" then return nil end
    if rec.claimed ~= nil and type(rec.claimed) ~= "boolean" then return nil end
    local zone
    if rec.zone ~= nil then
        if type(rec.zone) ~= "string" then return nil end
        zone = Util.SanitizeText(rec.zone, Data.MAX_ZONE_CHARS)
        if zone == "" then zone = nil end
    end
    return {
        id = rec.id, killer = rec.killer, victim = victim, victimName = rec.victimName,
        at = rec.at, kb = rec.kb == true, claimed = rec.claimed == true, zone = zone,
    }
end

---------------------------------------------------------------------------
-- Conflict resolution: last writer wins, with deterministic tie-breaks so
-- every client converges on the same record.
---------------------------------------------------------------------------

function Data.IsNewer(a, b)
    if a.updatedAt ~= b.updatedAt then return a.updatedAt > b.updatedAt end
    if a.updatedBy ~= b.updatedBy then return a.updatedBy > b.updatedBy end
    return Util.EntrySig(a) > Util.EntrySig(b)
end

--- What a replacement means for the user: "added", "updated", "removed" or "noop".
function Data.ClassifyChange(old, new)
    local oldAlive = old ~= nil and not old.deleted
    if new.deleted then
        return oldAlive and "removed" or "noop"
    end
    if not oldAlive then
        return "added"
    end
    return "updated"
end

--- Two records are the same "lineage" when they come from the same add (same adder,
--- same add time): later versions of it are edits. A record with a different lineage is
--- an independent add of the same player (two members listed them separately), not an edit.
function Data.SameLineage(a, b)
    return a.addedBy == b.addedBy and a.addedAt == b.addedAt
end

--- Removals always need permission; reason edits only when they edit the same lineage.
--- Independent adds are settled by last-writer-wins like everything else. Before this,
--- they were rejected as unauthorized edits forever and the guild's lists never converged.
function Data.NeedsPermission(kind, existing, new)
    if kind == "removed" then return true end
    if kind == "updated" then return Data.SameLineage(existing, new) end
    return false
end

--- Merges an entry (from a peer or local). Returns kind, entry on success, or nil, reason.
function Data:MergeEntry(rec, now)
    local clean = Data.ValidateEntry(rec, now)
    if not clean then return nil, "invalid" end
    local existing = self.store.entries[clean.key]
    if existing and not Data.IsNewer(clean, existing) then
        return nil, "stale"
    end
    local kind = Data.ClassifyChange(existing, clean)
    if Data.NeedsPermission(kind, existing, clean) and not self.canModify(clean.updatedBy, existing) then
        return nil, "denied"
    end
    self.store.entries[clean.key] = clean
    return kind, clean
end

---------------------------------------------------------------------------
-- Local edits. Each returns the stored entry (to broadcast) or nil, reason.
---------------------------------------------------------------------------

function Data:Add(first, surname, reason, actor, now, class)
    if not Util.IsValidNamePart(first) or (surname and not Util.IsValidNamePart(surname)) then
        return nil, "invalid-name"
    end
    reason = Util.SanitizeText(reason, Util.MAX_REASON_CHARS)
    if reason == "" then return nil, "no-reason" end
    local key = Util.CharacterKey(first, surname)
    local existing = self.store.entries[key]
    if existing and not existing.deleted then return nil, "exists" end
    -- a re-add must beat the tombstone, even if clocks disagree
    if existing and now <= existing.updatedAt then now = existing.updatedAt + 1 end
    local entry = {
        key = key, first = first, surname = surname, class = class, reason = reason,
        addedBy = actor, addedAt = now, updatedBy = actor, updatedAt = now, deleted = false,
    }
    local kind, stored = self:MergeEntry(entry, now)
    if not kind then return nil, stored end
    return stored
end

local function modified(self, key, actor, now, apply)
    local existing = self:GetEntry(key)
    if not existing then return nil, "not-found" end
    if not self.canModify(actor, existing) then return nil, "denied" end
    local copy = {}
    for k, v in pairs(existing) do copy[k] = v end
    apply(copy)
    copy.updatedBy = actor
    copy.updatedAt = now > existing.updatedAt and now or existing.updatedAt + 1
    local kind, stored = self:MergeEntry(copy, copy.updatedAt)
    if not kind then return nil, stored end
    return stored
end

function Data:UpdateReason(key, reason, actor, now)
    reason = Util.SanitizeText(reason, Util.MAX_REASON_CHARS)
    if reason == "" then return nil, "no-reason" end
    return modified(self, key, actor, now, function(e) e.reason = reason end)
end

function Data:Remove(key, actor, now)
    return modified(self, key, actor, now, function(e) e.deleted = true end)
end

---------------------------------------------------------------------------
-- Kill log
---------------------------------------------------------------------------

function Data.BuildKill(killer, victimFirst, victimSurname, at, killingBlow, claimed, zone)
    local victim = Util.CharacterKey(victimFirst, victimSurname)
    return {
        id = Util.KillId(killer, at, victim),
        killer = killer,
        victim = victim,
        victimName = Util.DisplayName(victimFirst, victimSurname),
        at = at,
        kb = killingBlow == true,
        claimed = claimed == true,
        zone = zone,
    }
end

--- Returns "new" / "upgraded" (killing blow learned later), stored kill; or nil, reason.
function Data:MergeKill(rec, now)
    local clean = Data.ValidateKill(rec, now)
    if not clean then return nil, "invalid" end
    local existing = self.store.kills[clean.id]
    if existing then
        if clean.kb and not existing.kb then
            existing.kb = true
            return "upgraded", existing
        end
        return nil, "known"
    end
    self.store.kills[clean.id] = clean
    return "new", clean
end

local function addKill(rows, byKiller, k)
    local id = Util.KeyFromText(k.killer) or strlower(k.killer)
    local row = byKiller[id]
    if not row then
        row = { killer = k.killer, kills = 0, killingBlows = 0, claimed = 0, lastAt = 0 }
        byKiller[id] = row
        rows[#rows + 1] = row
    end
    row.kills = row.kills + 1
    if k.kb then row.killingBlows = row.killingBlows + 1 end
    if k.claimed then row.claimed = row.claimed + 1 end
    if k.at > row.lastAt then
        row.lastAt = k.at
        row.lastVictim = k.victimName
    end
end

--- Rows sorted for display: { killer, kills, killingBlows, claimed, lastAt, lastVictim }.
--- With `since`, only kills at or after that time count (e.g. the last 24 hours).
function Data:Scoreboard(since)
    local rows, byKiller = {}, {}
    if not self.store then return rows end
    for _, k in pairs(self.store.kills) do
        if not since or k.at >= since then
            addKill(rows, byKiller, k)
        end
    end
    tsort(rows, function(a, b)
        if a.kills ~= b.kills then return a.kills > b.kills end
        if a.killingBlows ~= b.killingBlows then return a.killingBlows > b.killingBlows end
        return strlower(a.killer) < strlower(b.killer)
    end)
    return rows
end

function Data:KillCountsByVictim()
    local counts = {}
    if not self.store then return counts end
    for _, k in pairs(self.store.kills) do
        counts[k.victim] = (counts[k.victim] or 0) + 1
    end
    return counts
end

function Data:KillTotalFor(killer)
    local n = 0
    for _, k in pairs(self.store.kills) do
        if Util.KeyFromText(k.killer) == Util.KeyFromText(killer) then n = n + 1 end
    end
    return n
end

function Data:TotalKills()
    local n = 0
    for _ in pairs(self.store and self.store.kills or {}) do n = n + 1 end
    return n
end

---------------------------------------------------------------------------
-- Sync digests: records are spread over BUCKETS buckets by key; each bucket
-- digest is an order-independent sum of record hashes. Peers compare digests
-- and only exchange the buckets that differ.
---------------------------------------------------------------------------

local function bucketOf(id)
    return Util.Hash(id) % Data.BUCKETS + 1
end

function Data:BucketHashes()
    local e, k, mod = {}, {}, Util.HASH_MOD
    for i = 1, Data.BUCKETS do e[i], k[i] = 0, 0 end
    for key, rec in pairs(self.store.entries) do
        local b = bucketOf(key)
        e[b] = (e[b] + Util.Hash(Util.EntrySig(rec))) % mod
    end
    for id, rec in pairs(self.store.kills) do
        local b = bucketOf(id)
        k[b] = (k[b] + Util.Hash(Util.KillSig(rec))) % mod
    end
    return { e = e, k = k }
end

function Data.IsValidHashes(h)
    if type(h) ~= "table" or type(h.e) ~= "table" or type(h.k) ~= "table" then return false end
    for i = 1, Data.BUCKETS do
        if type(h.e[i]) ~= "number" or type(h.k[i]) ~= "number" then return false end
    end
    return true
end

--- Lists of bucket indexes that differ, for entries and kills.
function Data.DiffBuckets(mine, theirs)
    local eDiff, kDiff = {}, {}
    for i = 1, Data.BUCKETS do
        if mine.e[i] ~= theirs.e[i] then eDiff[#eDiff + 1] = i end
        if mine.k[i] ~= theirs.k[i] then kDiff[#kDiff + 1] = i end
    end
    return eDiff, kDiff
end

function Data.IsValidBucketList(list)
    if type(list) ~= "table" or #list > Data.BUCKETS then return false end
    for _, b in ipairs(list) do
        if type(b) ~= "number" or b < 1 or b > Data.BUCKETS or b % 1 ~= 0 then return false end
    end
    return true
end

function Data:RecordsInBuckets(eBuckets, kBuckets)
    local wantE, wantK = {}, {}
    for _, b in ipairs(eBuckets) do wantE[b] = true end
    for _, b in ipairs(kBuckets) do wantK[b] = true end
    local entries, kills = {}, {}
    if next(wantE) then
        for key, rec in pairs(self.store.entries) do
            if wantE[bucketOf(key)] then entries[#entries + 1] = rec end
        end
    end
    if next(wantK) then
        for id, rec in pairs(self.store.kills) do
            if wantK[bucketOf(id)] then kills[#kills + 1] = rec end
        end
    end
    return entries, kills
end
