-- Loads the pure addon modules into a fresh namespace, the way the WoW client
-- would (each file receives `addonName, ns` as varargs).
local helpers = {}

function helpers.load(files)
    local ns = {}
    for _, file in ipairs(files or { "Util.lua", "Data.lua" }) do
        local chunk = assert(loadfile(file))
        chunk("Spitlist", ns)
    end
    return ns
end

--- A Data instance with a fresh store; permission check allows everything unless given.
function helpers.newData(canModify)
    local ns = helpers.load()
    local Data = ns.Data
    Data:SetStore(Data.NewStore())
    Data:SetPermissionCheck(canModify or function() return true end)
    return Data, ns.Util, ns
end

--- Copies a table through a "wire": nested tables are copied, as AceSerializer would.
function helpers.wire(t)
    if type(t) ~= "table" then return t end
    local copy = {}
    for k, v in pairs(t) do copy[k] = helpers.wire(v) end
    return copy
end

return helpers
