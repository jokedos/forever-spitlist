-- Spitlist: adds a red "Spitlist: <reason>" line to unit tooltips of listed players.

local _, ns = ...
local Util, Data, L = ns.Util, ns.Data, ns.L

local Tooltip = {}
ns.Tooltip = Tooltip

local function addLine(tooltip, unit)
    if not ns:Settings().tooltip or not Data.store then return end
    unit = ns.SafeString(unit)
    if not unit or not ns.SafeBool(UnitIsPlayer(unit)) then return end
    local name, realm = UnitName(unit)
    name, realm = ns.SafeString(name), ns.SafeString(realm)
    if not name then return end
    local entry = Data:IsListed(name, Util.NormalizeRealm(realm) or ns.playerRealm)
    if not entry then return end
    tooltip:AddLine(string.format(L["Spitlist: %s"], entry.reason), 1, 0.25, 0.25, true)
    tooltip:AddLine(string.format(L["added by %s"], Util.ShortName(entry.addedBy)), 0.7, 0.7, 0.7)
end

local function fromTooltip(tooltip)
    if not tooltip.GetUnit then return end
    local ok, _, unit = pcall(tooltip.GetUnit, tooltip)
    if ok then addLine(tooltip, unit) end
end

function Tooltip:Init()
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum.TooltipDataType then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tooltip)
            fromTooltip(tooltip)
        end)
    elseif GameTooltip:HasScript("OnTooltipSetUnit") then
        GameTooltip:HookScript("OnTooltipSetUnit", fromTooltip)
    end
end
