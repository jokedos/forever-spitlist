-- Integration test: two simulated clients sync through the real Init/Util/Data/Comm code
-- and the real LibStub + AceSerializer. Only the WoW transport and timers are stubbed.

local NOW = 1766400000

-- Minimal WoW environment shared by all clients in this spec.
local env = { timers = {}, wire = {} }

local function installStubs()
    _G.CreateFrame = function() return { SetScript = function() end, RegisterEvent = function() end } end
    _G.C_Timer = {
        After = function(_, fn) env.timers[#env.timers + 1] = fn end,
        NewTimer = function(_, fn)
            local t = { fn = fn }
            function t:Cancel() self.fn = nil end
            env.timers[#env.timers + 1] = function() if t.fn then t.fn() end end
            return t
        end,
    }
    _G.GetTime = function() return NOW end
    _G.GetServerTime = function() return NOW end
    _G.IsInGuild = function() return true end
    _G.Enum = { SendAddonMessageResult = { Success = 0 } }
    _G.geterrorhandler = function() return error end
    _G.DEFAULT_CHAT_FRAME = { AddMessage = function() end }
    if not _G.LibStub then dofile("Libs/LibStub/LibStub.lua") end
    if not LibStub("AceSerializer-3.0", true) then dofile("Libs/AceSerializer-3.0/AceSerializer-3.0.lua") end
    local fake = LibStub("AceComm-3.0", true) or LibStub:NewLibrary("AceComm-3.0", 999)
    function fake:Embed(target)
        target.RegisterComm = function() end
        target.SendCommMessage = function(self, prefix, text, dist, to, _, cb, arg)
            env.wire[#env.wire + 1] = { from = self.wireName, prefix = prefix, text = text, dist = dist, to = to }
            if cb then cb(arg, #text, #text, 0) end
        end
    end
end

-- `wireName` is how this client's name arrives at others (Forever adds a backend realm).
local function newClient(first, surname, wireName)
    local ns = {}
    for _, f in ipairs({ "Init.lua", "Util.lua", "Data.lua", "Comm.lua" }) do
        assert(loadfile(f))("Spitlist", ns)
    end
    ns.Comm.wireName = wireName
    ns.playerFull = ns.Util.DisplayName(first, surname)
    ns.playerKey = ns.Util.CharacterKey(first, surname)
    ns.guildKey, ns.version = "Community Frog", "v1.0.1"
    ns.Data:SetStore(ns.Data.NewStore())
    ns.Data:SetPermissionCheck(function(actor, existing) -- adder only (no officers here)
        return existing ~= nil and ns.Util.KeyFromText(actor) == ns.Util.KeyFromText(existing.addedBy)
    end)
    ns.Permissions = { AcceptsWhisperFrom = function() return true end }
    ns.Notify = { SyncSummary = function() end, EntryChanged = function() end, Kill = function() end }
    ns.Fire = function() end
    return ns
end

local function pump(clients)
    for _ = 1, 50 do
        if #env.wire == 0 and #env.timers == 0 then return end
        local msgs = env.wire
        env.wire = {}
        for _, m in ipairs(msgs) do
            for _, c in ipairs(clients) do
                local me = c.Comm.wireName
                local isTarget = m.dist == "WHISPER" and m.to == c.playerFull -- server delivers to the bare name only
                if (m.dist == "GUILD" and m.from ~= me) or isTarget then
                    c.Comm:OnCommReceived(m.prefix, m.text, m.dist, m.from)
                end
            end
        end
        local timers = env.timers
        env.timers = {}
        for _, fn in ipairs(timers) do fn() end
    end
end

local function keys(c)
    local list = {}
    for _, e in ipairs(c.Data:List()) do list[#list + 1] = e.key end
    table.sort(list)
    return list
end

describe("Sync between two clients", function()
    local A, B

    before_each(function()
        installStubs()
        env.timers, env.wire = {}, {}
        -- senders arrive with a backend-realm suffix, as observed on Forever
        A = newClient("Totemgoblin", "Gobo", "Totemgoblin Gobo-ClassicBetaPvP2")
        B = newClient("Righteous", "Goon", "Righteous Goon-ClassicBetaPvP")
    end)

    it("exchanges entries both ways on login (HELLO -> HI -> SYNC)", function()
        A.Data:Add("Gankmaster", "Vile", "ganked", A.playerFull, NOW - 100, "ROGUE")
        A.Data:Add("Ninja", "Looter", "ninja", A.playerFull, NOW - 90)
        B.Data:Add("Toxic", "Tank", "rude", B.playerFull, NOW - 80, "WARRIOR")
        A.Comm:SendHello(true)
        pump({ A, B })
        assert.are.same({ "gankmaster vile", "ninja looter", "toxic tank" }, keys(A))
        assert.are.same(keys(A), keys(B))
    end)

    it("whispers to the bare name, never to Name-Realm (the Forever server refuses those)", function()
        B.Data:Add("Toxic", "Tank", "rude", B.playerFull, NOW - 80)
        A.Comm:SendHello(true)
        local whisperTargets = {}
        local realSend = A.Comm.SendCommMessage
        for _, c in ipairs({ A, B }) do
            local send = c.Comm.SendCommMessage
            c.Comm.SendCommMessage = function(self, prefix, text, dist, to, ...)
                if dist == "WHISPER" then whisperTargets[#whisperTargets + 1] = to end
                return send(self, prefix, text, dist, to, ...)
            end
        end
        pump({ A, B })
        assert.is_true(#whisperTargets >= 2)
        for _, to in ipairs(whisperTargets) do
            assert.is_nil(to:find("-", 1, true))
        end
        assert.are.same({ "toxic tank" }, keys(A))
        A.Comm.SendCommMessage = realSend
    end)

    it("converges when both members listed the same player independently", function()
        A.Data:Add("Ninja", "Looter", "A's reason", A.playerFull, NOW - 100)
        B.Data:Add("Ninja", "Looter", "B's reason", B.playerFull, NOW - 50)
        A.Comm:SendHello(true)
        pump({ A, B })
        assert.are.same(A.Data:BucketHashes(), B.Data:BucketHashes())
        assert.are.equal("B's reason", A.Data:GetEntry("ninja looter").reason)
    end)

    it("delivers live adds to guild mates", function()
        local entry = A.Data:Add("Afk", "Healer", "afk all run", A.playerFull, NOW)
        A.Comm:BroadcastEntry(entry)
        pump({ A, B })
        assert.are.equal("afk all run", B.Data:GetEntry("afk healer").reason)
    end)
end)
