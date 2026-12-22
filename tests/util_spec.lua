local helpers = require("tests.helpers")
local Util = helpers.load({ "Util.lua" }).Util

describe("Util names", function()
    it("splits and capitalizes Name-Realm", function()
        local name, realm = Util.SplitFullName("gANKmaster-Some Realm")
        assert.are.equal("Gankmaster", name)
        assert.are.equal("SomeRealm", realm)
    end)

    it("uses the default realm when none is given", function()
        local name, realm = Util.SplitFullName("  bob ", "Home")
        assert.are.equal("Bob", name)
        assert.are.equal("Home", realm)
    end)

    it("normalizes realms like GetNormalizedRealmName", function()
        assert.are.equal("AzjolNerub", Util.NormalizeRealm("Azjol-Nerub"))
        assert.are.equal("Kel'Thuzad", Util.NormalizeRealm("Kel'Thuzad"))
        assert.is_nil(Util.NormalizeRealm(""))
    end)

    it("builds case-insensitive keys", function()
        assert.are.equal(Util.Key("Bob", "Realm"), Util.Key("BOB", "realm"))
        assert.is_true(Util.SameName("Bob-Realm", "bob-REALM"))
    end)

    it("validates names", function()
        assert.is_true(Util.IsValidName("Gankmaster"))
        assert.is_true(Util.IsValidName("Ätsch"))
        assert.is_false(Util.IsValidName("Bob Smith"))
        assert.is_false(Util.IsValidName("Bob1"))
        assert.is_false(Util.IsValidName("B|cff"))
        assert.is_false(Util.IsValidName(nil))
        assert.is_true(Util.IsValidFullName("Bob-Realm"))
        assert.is_false(Util.IsValidFullName("Bob"))
        assert.is_true(Util.IsValidName("Åsa"))
        assert.is_true(Util.IsValidName("Väinö"))
        assert.is_false(Util.IsValidName("Bob_"))
        assert.is_true(Util.IsValidRealm("Kel'Thuzad"))
        assert.is_false(Util.IsValidRealm("Two Words"))
    end)

    it("keeps UTF-8 letters intact when trimming and sanitizing", function()
        assert.are.equal("Väinö", Util.Trim("  Väinö \t"))
        assert.are.equal("Ärrä söi pöllön", Util.SanitizeText("Ärrä  söi\npöllön"))
        local name, realm = Util.SplitFullName("väinö-Mörkö", "X")
        assert.are.equal("Väinö", name)
        assert.are.equal("Mörkö", realm)
    end)

    it("changes case of ASCII letters only", function()
        assert.are.equal("äbc-xyz", Util.Lower("äBC-XYZ"))
        assert.are.equal("Ä\195\164", Util.Lower("Ä\195\164")) -- UTF-8 bytes untouched
        assert.are.equal("väinö-realm", Util.Key("Väinö", "REALM"))
    end)

    it("keeps multibyte first letters intact when capitalizing", function()
        assert.are.equal("Ätsch", Util.Capitalize("ÄTSCH"))
    end)
end)

describe("Util.CleanNameInput (pasted names)", function()
    local cases = {
        { "Gankmaster - Doom Howl", "Gankmaster-Doom Howl" },
        { "[Gankmaster]", "Gankmaster" },
        { "|cffc41f3bGankmaster|r", "Gankmaster" },
        { "|Hplayer:Gankmaster-Realm|h[Gankmaster]|h", "Gankmaster" },
        { "Gankmaster\194\160", "Gankmaster" },
        { "\226\128\139Gankmaster\239\187\191", "Gankmaster" },
        { "\"Gankmaster-Kel'Thuzad\"\n", "Gankmaster-Kel'Thuzad" },
        { "Väinö", "Väinö" },
    }
    for _, case in ipairs(cases) do
        it("cleans " .. case[1], function()
            assert.are.equal(case[2], Util.CleanNameInput(case[1]))
        end)
    end

    it("produces a valid name and realm after splitting", function()
        local name, realm = Util.SplitFullName(Util.CleanNameInput("  gankmaster - Doom Howl\194\160"), "Home")
        assert.are.equal("Gankmaster", name)
        assert.are.equal("DoomHowl", realm)
        assert.is_true(Util.IsValidName(name) and Util.IsValidRealm(realm))
    end)
end)

describe("Util text", function()
    it("strips escape sequences and control characters", function()
        local s = Util.SanitizeText("|cffff0000red|r\nline\ttab  ", 140)
        assert.are.equal("cffff0000redr line tab", s)
    end)

    it("truncates by UTF-8 characters without breaking them", function()
        assert.are.equal("ääa", Util.Utf8Truncate("ääab", 3))
        assert.are.equal(3, Util.Utf8Len("ääa"))
        local long = string.rep("x", 200)
        assert.are.equal(140, #Util.SanitizeText(long))
    end)
end)

describe("Util hashing and versions", function()
    it("hashes deterministically", function()
        assert.are.equal(Util.Hash("abc"), Util.Hash("abc"))
        assert.is_true(Util.Hash("abc") ~= Util.Hash("acb"))
        assert.is_true(Util.Hash(string.rep("z", 1000)) < Util.HASH_MOD)
    end)

    it("compares versions", function()
        assert.are.equal(1, Util.CompareVersions("v1.2.0", "1.1.9"))
        assert.are.equal(0, Util.CompareVersions("v1.2.3", "1.2.3"))
        assert.are.equal(-1, Util.CompareVersions("1.2.3", "1.10.0"))
        assert.is_nil(Util.CompareVersions("dev", "1.0.0"))
    end)

    it("builds kill ids", function()
        assert.are.equal("alice-realm:1700000000:bob-realm", Util.KillId("Alice-Realm", 1700000000, "bob-realm"))
    end)
end)
