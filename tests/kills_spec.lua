local helpers = require("tests.helpers")
local Kills = helpers.load({ "Util.lua", "Data.lua", "Kills.lua" }).Kills

describe("Kills honor-gain parsing", function()
    local patterns = {
        Kills.PatternFromFormat("%s dies, honorable kill Rank: %s (Estimated Honor Points: %d)"),
        Kills.PatternFromFormat("%s dies, honorable kill (Estimated Honor Points: %d)"),
    }

    it("extracts the victim from the ranked message", function()
        local text = "Gankmaster dies, honorable kill Rank: Knight (Estimated Honor Points: 42)"
        assert.are.equal("Gankmaster", Kills.ParseHonorGain(text, patterns))
    end)

    it("extracts cross-realm names and the unranked variant", function()
        local text = "Gankmaster-OtherRealm dies, honorable kill (Estimated Honor Points: 7)"
        assert.are.equal("Gankmaster-OtherRealm", Kills.ParseHonorGain(text, patterns))
    end)

    it("ignores unrelated honor messages", function()
        assert.is_nil(Kills.ParseHonorGain("You have been awarded 50 honor points.", patterns))
    end)

    it("handles positional format strings", function()
        local p = Kills.PatternFromFormat("%1$s stirbt, ehrenhafter Sieg Rang: %2$s (Geschätzte Ehrenpunkte: %3$d)")
        assert.are.equal("Gankmaster", ("Gankmaster stirbt, ehrenhafter Sieg Rang: Ritter (Geschätzte Ehrenpunkte: 3)"):match(p))
    end)
end)
