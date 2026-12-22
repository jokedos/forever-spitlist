local helpers = require("tests.helpers")
local Util = helpers.load({ "Util.lua" }).Util

describe("Util.ParseCharacter (Forever names: first name + optional surname)", function()
    local cases = {
        -- input                                  first          surname
        { "Elroy",                                "Elroy",       nil },
        { "Elroy Jenkins",                        "Elroy",       "Jenkins" },
        { "elroy jenkins",                        "Elroy",       "Jenkins" },
        { "  Elroy   Jenkins  ",                  "Elroy",       "Jenkins" },
        { "Elroy-ClassicBetaPvP2",                "Elroy",       nil },       -- backend realm suffix dropped
        { "Elroy Jenkins-ClassicBetaPvP2",        "Elroy",       "Jenkins" },
        { "Elroy Jenkins - Some Realm",           "Elroy",       "Jenkins" },
        { "[|cffc41f3bElroy Jenkins|r]",          "Elroy",       "Jenkins" }, -- pasted link / colors
        { "Elroy\194\160Jenkins",                 "Elroy",       "Jenkins" }, -- no-break space
        { "\226\128\139Elroy Jenkins\239\187\191", "Elroy",     "Jenkins" }, -- zero-width / BOM
        { "Väinö Mörkö",                          "Väinö",       "Mörkö" },
        { "MCALLISTER",                           "Mcallister",  nil },       -- Forever rule: rest lowercase
    }
    for _, case in ipairs(cases) do
        it("parses " .. string.format("%q", case[1]), function()
            local first, surname = Util.ParseCharacter(case[1])
            assert.are.equal(case[2], first)
            assert.are.equal(case[3], surname)
        end)
    end

    it("rejects things that can't be a character name", function()
        for _, bad in ipairs({ "", "   ", "E", "Elroy Leeroy Jenkins", "Elroy1", "Elroy_J", "B|cff", "Elroy J" }) do
            assert.is_nil(Util.ParseCharacter(bad))
        end
        assert.is_nil(Util.ParseCharacter(nil))
    end)
end)

describe("Util identity keys", function()
    it("builds case-insensitive keys with and without surname", function()
        assert.are.equal("elroy jenkins", Util.CharacterKey("Elroy", "Jenkins"))
        assert.are.equal("elroy", Util.CharacterKey("Elroy", nil))
        assert.are.equal(Util.KeyFromText("ELROY jenkins-Realm"), Util.CharacterKey("Elroy", "Jenkins"))
        assert.are.equal("väinö mörkö", Util.CharacterKey("Väinö", "Mörkö")) -- UTF-8 bytes untouched
    end)

    it("treats a first name alone as a different character than first + surname", function()
        assert.is_true(Util.KeyFromText("Elroy") ~= Util.KeyFromText("Elroy Jenkins"))
    end)

    it("compares message senders leniently (senders may omit the surname)", function()
        assert.is_true(Util.SameCharacter("Elroy Jenkins", "elroy jenkins-Realm"))
        assert.is_true(Util.SameCharacter("Elroy", "Elroy Jenkins"))
        assert.is_false(Util.SameCharacter("Elroy Jenkins", "Elroy Smith"))
        assert.is_false(Util.SameCharacter("Elroy", "Leeroy"))
        assert.is_false(Util.SameCharacter("Elroy", nil))
    end)

    it("formats display names", function()
        assert.are.equal("Elroy Jenkins", Util.DisplayName("Elroy", "Jenkins"))
        assert.are.equal("Elroy", Util.DisplayName("Elroy"))
        assert.are.equal("Elroy Jenkins", Util.ShortName("Elroy Jenkins-ClassicBetaPvP"))
    end)

    it("changes case of ASCII letters only", function()
        assert.are.equal("äbc-xyz", Util.Lower("äBC-XYZ"))
        assert.are.equal(Util.KeyFromText("ÄTSCH MÖRKÖ"), Util.KeyFromText("Ätsch Mörkö"))
        assert.are.equal(Util.KeyFromText("ätsch mörkö"), Util.KeyFromText("Ätsch Mörkö"))
        assert.are.equal("Ätsch", Util.Capitalize("Ätsch"))
        assert.are.equal("Ätsch", Util.Capitalize("äTSCH"))
        assert.are.equal("Mörkö", Util.Capitalize("MÖRKÖ"))
        assert.are.equal("Elroy", Util.Capitalize("eLROY"))
        assert.are.equal("\195\151", Util.Capitalize("\195\151")) -- × is not a letter
    end)
end)

describe("Util text", function()
    it("keeps UTF-8 letters intact when trimming and sanitizing", function()
        assert.are.equal("Väinö", Util.Trim("  Väinö \t"))
        assert.are.equal("Ärrä söi pöllön", Util.SanitizeText("Ärrä  söi\npöllön"))
    end)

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
        assert.are.equal("alice ash:1700000000:bob", Util.KillId("Alice Ash", 1700000000, "bob"))
    end)
end)
