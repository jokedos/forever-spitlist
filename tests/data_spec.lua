local helpers = require("tests.helpers")

local NOW = 1766300000
local ALICE, BOB, OFFICER = "Alice Ashwood", "Bob Bramble", "Olga Oak"

-- Permission rule used in most tests: adder or Olga (officer) may modify.
local function rule(actor, existing)
    return (existing and actor == existing.addedBy) or actor == OFFICER
end

describe("Data entries", function()
    local Data, Util

    before_each(function()
        Data, Util = helpers.newData(rule)
    end)

    it("adds and finds a player case-insensitively", function()
        local e = Data:Add("Gankmaster", "Vile", "ninja looted", ALICE, NOW, "ROGUE")
        assert.is_not_nil(e)
        assert.are.equal("gankmaster vile", e.key)
        assert.are.equal(e, Data:IsListed("GANKMASTER", "vile"))
        assert.are.equal(1, Data:Count())
    end)

    it("matches exactly: a surname-less entry doesn't match a character with a surname", function()
        Data:Add("Elroy", nil, "typed without surname", ALICE, NOW)
        assert.is_not_nil(Data:IsListed("Elroy", nil))
        assert.is_nil(Data:IsListed("Elroy", "Jenkins"))
        Data:Add("Elroy", "Jenkins", "the real one", ALICE, NOW)
        assert.are.equal("the real one", Data:IsListed("Elroy", "Jenkins").reason)
        assert.are.equal(2, Data:Count())
    end)

    it("rejects duplicates, empty reasons and bad names", function()
        Data:Add("Gankmaster", "Vile", "x", ALICE, NOW)
        local _, err = Data:Add("Gankmaster", "Vile", "again", BOB, NOW)
        assert.are.equal("exists", err)
        _, err = Data:Add("Other", nil, "   ", ALICE, NOW)
        assert.are.equal("no-reason", err)
        _, err = Data:Add("Bad Name", "Realm", "x", ALICE, NOW)
        assert.are.equal("invalid-name", err)
        _, err = Data:Add("Fine", "Bad1", "x", ALICE, NOW)
        assert.are.equal("invalid-name", err)
    end)

    it("sanitizes reasons", function()
        local e = Data:Add("Gankmaster", "Vile", "|Hitem:1|h[evil]|h link", ALICE, NOW)
        assert.is_nil(e.reason:find("|", 1, true))
    end)

    it("lets the adder and officers remove, but not others", function()
        Data:Add("Gankmaster", "Vile", "x", ALICE, NOW)
        local _, err = Data:Remove("gankmaster vile", BOB, NOW + 1)
        assert.are.equal("denied", err)
        assert.is_not_nil(Data:Remove("gankmaster vile", OFFICER, NOW + 1))
        assert.is_nil(Data:GetEntry("gankmaster vile"))
        assert.is_true(Data.store.entries["gankmaster vile"].deleted) -- tombstone kept
    end)

    it("allows re-adding after removal, newer than the tombstone", function()
        Data:Add("Gankmaster", "Vile", "x", ALICE, NOW)
        Data:Remove("gankmaster vile", ALICE, NOW + 10)
        local e = Data:Add("Gankmaster", "Vile", "back again", BOB, NOW + 5) -- clock behind the tombstone
        assert.is_not_nil(e)
        assert.are.equal(NOW + 11, e.updatedAt)
        assert.are.equal(BOB, e.addedBy)
    end)

    it("updates the reason with a newer timestamp", function()
        Data:Add("Gankmaster", "Vile", "x", ALICE, NOW)
        local e = Data:UpdateReason("gankmaster vile", "worse", ALICE, NOW)
        assert.are.equal("worse", e.reason)
        assert.are.equal(NOW + 1, e.updatedAt)
    end)
end)

describe("Data merge (sync)", function()
    local Data, Util

    before_each(function()
        Data, Util = helpers.newData(rule)
    end)

    local function entry(overrides)
        local e = {
            key = "gankmaster vile", first = "Gankmaster", surname = "Vile", reason = "ganked lowbies",
            addedBy = ALICE, addedAt = NOW, updatedBy = ALICE, updatedAt = NOW, deleted = false,
        }
        for k, v in pairs(overrides or {}) do e[k] = v end
        return e
    end

    it("accepts a new entry from a peer", function()
        local kind = Data:MergeEntry(entry(), NOW)
        assert.are.equal("added", kind)
    end)

    it("ignores stale and identical records", function()
        Data:MergeEntry(entry({ updatedAt = NOW + 5, addedAt = NOW }), NOW + 5)
        local kind, why = Data:MergeEntry(entry(), NOW + 5)
        assert.is_nil(kind)
        assert.are.equal("stale", why)
    end)

    it("rejects malformed and far-future records", function()
        assert.is_nil(Data:MergeEntry(entry({ key = "someone-else" }), NOW))
        assert.is_nil(Data:MergeEntry(entry({ updatedAt = NOW + 100000 }), NOW))
        assert.is_nil(Data:MergeEntry(entry({ addedBy = "not a real name" }), NOW))
        assert.is_nil(Data:MergeEntry(entry({ updatedBy = "B0b" }), NOW))
        assert.is_nil(Data:MergeEntry(entry({ surname = "V1le" }), NOW))
        assert.is_nil(Data:MergeEntry(entry({ surname = "Other" }), NOW)) -- key no longer matches
        assert.is_nil(Data:MergeEntry(entry({ class = "rogue" }), NOW))
        assert.is_nil(Data:MergeEntry("not a table", NOW))
    end)

    it("denies removals by players who may not remove", function()
        Data:MergeEntry(entry(), NOW)
        local kind, why = Data:MergeEntry(entry({ deleted = true, updatedBy = BOB, updatedAt = NOW + 1 }), NOW + 1)
        assert.is_nil(kind)
        assert.are.equal("denied", why)
    end)

    it("converges when two members add the same player independently", function()
        local a = helpers.newData(rule)
        local b = helpers.newData(rule)
        a:Add("Ninja", "Looter", "A's reason", ALICE, NOW)
        b:Add("Ninja", "Looter", "B's reason", BOB, NOW + 50)
        local ea = helpers.wire(a.store.entries["ninja looter"])
        local eb = helpers.wire(b.store.entries["ninja looter"])
        assert.are.equal("updated", (a:MergeEntry(eb, NOW + 60))) -- not "denied": it's not an edit of A's entry
        assert.is_nil((b:MergeEntry(ea, NOW + 60)))               -- older: stale
        assert.are.same(a.store.entries, b.store.entries)
        assert.are.equal("B's reason", a:GetEntry("ninja looter").reason)
    end)

    it("still denies removing someone else's entry, even with a forged lineage", function()
        Data:MergeEntry(entry(), NOW)
        local forged = entry({ deleted = true, addedBy = BOB, updatedBy = BOB, addedAt = NOW + 1, updatedAt = NOW + 1 })
        local kind, why = Data:MergeEntry(forged, NOW + 1)
        assert.is_nil(kind)
        assert.are.equal("denied", why)
    end)

    it("still denies editing the reason of someone else's entry", function()
        Data:MergeEntry(entry(), NOW)
        local kind, why = Data:MergeEntry(entry({ reason = "edited", updatedBy = BOB, updatedAt = NOW + 1 }), NOW + 1)
        assert.is_nil(kind)
        assert.are.equal("denied", why)
    end)

    it("converges: two replicas end up identical regardless of order", function()
        local updates = {
            entry(),
            entry({ reason = "officer edit", updatedBy = OFFICER, updatedAt = NOW + 3 }),
            entry({ deleted = true, updatedBy = ALICE, updatedAt = NOW + 3 }), -- same time, different writer
        }
        local a = helpers.newData(rule)
        local b = helpers.newData(rule)
        for i = 1, #updates do a:MergeEntry(helpers.wire(updates[i]), NOW + 10) end
        for i = #updates, 1, -1 do b:MergeEntry(helpers.wire(updates[i]), NOW + 10) end
        assert.are.same(a.store.entries, b.store.entries)
        assert.are.same(a:BucketHashes(), b:BucketHashes())
    end)
end)

describe("Data kills and scoreboard", function()
    local Data

    before_each(function()
        Data = helpers.newData()
    end)

    it("records kills once and upgrades to a killing blow", function()
        local k = Data.BuildKill(ALICE, "Gankmaster", "Vile", NOW, false, false, "Duskwood")
        assert.are.equal("new", (Data:MergeKill(helpers.wire(k), NOW)))
        assert.is_nil((Data:MergeKill(helpers.wire(k), NOW)))
        k.kb = true
        assert.are.equal("upgraded", (Data:MergeKill(helpers.wire(k), NOW)))
        assert.are.equal(1, Data:TotalKills())
    end)

    it("rejects kills whose id doesn't match their content", function()
        local k = Data.BuildKill(ALICE, "Gankmaster", "Vile", NOW, true)
        k.killer = BOB -- forged credit
        assert.is_nil((Data:MergeKill(k, NOW)))
    end)

    it("ranks members by kills, then killing blows", function()
        Data:MergeKill(Data.BuildKill(ALICE, "Gankmaster", "Vile", NOW, false), NOW + 100)
        Data:MergeKill(Data.BuildKill(ALICE, "Other", nil, NOW + 1, false), NOW + 100)
        Data:MergeKill(Data.BuildKill(BOB, "Gankmaster", "Vile", NOW + 2, true), NOW + 100)
        Data:MergeKill(Data.BuildKill(BOB, "Other", nil, NOW + 3, true, true), NOW + 100)
        Data:MergeKill(Data.BuildKill(OFFICER, "Other", nil, NOW + 4, true), NOW + 100)
        local rows = Data:Scoreboard()
        assert.are.equal(BOB, rows[1].killer)
        assert.are.equal(2, rows[1].kills)
        assert.are.equal(2, rows[1].killingBlows)
        assert.are.equal(1, rows[1].claimed)
        assert.are.equal("Other", rows[1].lastVictim)
        assert.are.equal(ALICE, rows[2].killer)
        assert.are.equal(OFFICER, rows[3].killer)
        assert.are.equal(3, Data:KillCountsByVictim()["other"])
        assert.are.equal(2, Data:KillTotalFor("bob bramble"))
    end)

    it("limits the scoreboard to recent kills (frog of the day)", function()
        Data:MergeKill(Data.BuildKill(ALICE, "Gankmaster", "Vile", NOW - 90000, true), NOW)
        Data:MergeKill(Data.BuildKill(ALICE, "Other", nil, NOW - 80000, true), NOW)
        Data:MergeKill(Data.BuildKill(BOB, "Gankmaster", "Vile", NOW - 3600, false), NOW)
        local today = Data:Scoreboard(NOW - 86400)
        assert.are.equal(2, #today)
        assert.are.equal(1, today[1].kills) -- Alice's 25h-old kill no longer counts
        assert.are.equal(ALICE, Data:Scoreboard()[1].killer)
        assert.are.same({}, Data:Scoreboard(NOW))
    end)
end)

describe("Data bucket sync", function()
    it("finds exactly the differing buckets and exchanging them converges", function()
        local a = helpers.newData()
        local b = helpers.newData()
        for i, name in ipairs({ "Aaa", "Bbb", "Ccc", "Ddd", "Eee" }) do
            a:Add(name, "Realm", "reason " .. i, ALICE, NOW + i)
            b:MergeEntry(helpers.wire(a.store.entries[name:lower() .. " realm"]), NOW + 10)
        end
        a:Add("Onlya", "Realm", "a only", ALICE, NOW + 20)
        b:Add("Onlyb", "Realm", "b only", BOB, NOW + 21)
        a:MergeKill(a.BuildKill(ALICE, "Aaa", "Realm", NOW + 30, true), NOW + 30)

        local eDiff, kDiff = a.DiffBuckets(a:BucketHashes(), b:BucketHashes())
        assert.is_true(#eDiff >= 1 and #eDiff <= 2)
        assert.are.equal(1, #kDiff)

        -- A sends its side of the buckets, B answers with its side (the SYNC exchange)
        local ae, ak = a:RecordsInBuckets(eDiff, kDiff)
        local be, bk = b:RecordsInBuckets(eDiff, kDiff)
        for _, r in ipairs(ae) do b:MergeEntry(helpers.wire(r), NOW + 40) end
        for _, r in ipairs(ak) do b:MergeKill(helpers.wire(r), NOW + 40) end
        for _, r in ipairs(be) do a:MergeEntry(helpers.wire(r), NOW + 40) end
        for _, r in ipairs(bk) do a:MergeKill(helpers.wire(r), NOW + 40) end

        assert.are.same(a:BucketHashes(), b:BucketHashes())
        assert.are.equal(7, a:Count())
        assert.are.equal(7, b:Count())
    end)

    it("validates digests and bucket lists from peers", function()
        local Data = helpers.newData()
        assert.is_true(Data.IsValidHashes(Data:BucketHashes()))
        assert.is_false(Data.IsValidHashes({ e = {}, k = {} }))
        assert.is_true(Data.IsValidBucketList({ 1, 16 }))
        assert.is_false(Data.IsValidBucketList({ 0 }))
        assert.is_false(Data.IsValidBucketList({ 1.5 }))
    end)
end)
