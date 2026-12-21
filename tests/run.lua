-- Minimal busted-compatible runner, so tests run with plain Lua/LuaJIT:
--   luajit tests/run.lua
-- CI runs the same specs with real busted.
package.path = "./?.lua;" .. package.path

local results = { passed = 0, failed = 0, failures = {} }
local stack, beforeEach = {}, {}

local function deepEqual(a, b)
    if type(a) ~= type(b) then return false end
    if type(a) ~= "table" then return a == b end
    for k, v in pairs(a) do if not deepEqual(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end

local function fmt(v)
    if type(v) == "string" then return string.format("%q", v) end
    return tostring(v)
end

local function check(ok, message) if not ok then error(message, 3) end end

_G.assert = setmetatable({
    are = {
        same = function(e, a) check(deepEqual(e, a), "expected same table/value, got " .. fmt(a)) end,
        equal = function(e, a) check(e == a, "expected " .. fmt(e) .. ", got " .. fmt(a)) end,
    },
    is_true = function(v) check(v == true, "expected true, got " .. fmt(v)) end,
    is_false = function(v) check(v == false, "expected false, got " .. fmt(v)) end,
    is_nil = function(v) check(v == nil, "expected nil, got " .. fmt(v)) end,
    is_not_nil = function(v) check(v ~= nil, "expected a value, got nil") end,
    truthy = function(v) check(v, "expected truthy, got " .. fmt(v)) end,
    falsy = function(v) check(not v, "expected falsy, got " .. fmt(v)) end,
}, { __call = function(_, v, msg) if not v then error(msg or "assertion failed", 2) end return v end })
assert.equals = assert.are.equal

function _G.describe(name, fn)
    table.insert(stack, name)
    local saved = #beforeEach
    fn()
    for i = #beforeEach, saved + 1, -1 do beforeEach[i] = nil end
    table.remove(stack)
end

function _G.before_each(fn) table.insert(beforeEach, fn) end

function _G.it(name, fn)
    local full = table.concat(stack, " ") .. " " .. name
    local ok, err = pcall(function()
        for _, setup in ipairs(beforeEach) do setup() end
        fn()
    end)
    if ok then
        results.passed = results.passed + 1
        io.write(".")
    else
        results.failed = results.failed + 1
        table.insert(results.failures, full .. "\n    " .. tostring(err))
        io.write("F")
    end
end

local specs = {}
local p = io.popen("ls tests/*_spec.lua")
for line in p:lines() do specs[#specs + 1] = line end
p:close()
for _, spec in ipairs(specs) do dofile(spec) end

print(string.format("\n%d passed, %d failed", results.passed, results.failed))
for _, f in ipairs(results.failures) do print("FAIL: " .. f) end
os.exit(results.failed == 0 and 0 or 1)
