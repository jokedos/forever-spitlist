-- Spitlist: the "Scoreboard" tab: spittable kills per guild member.

local _, ns = ...
local Util, Data, L = ns.Util, ns.Data, ns.L

local ScoreboardTab = {}
ns.UI:RegisterTab("scoreboard", ScoreboardTab)

local function initRow(row, item)
    local r = item.row
    row.Col1:SetText(tostring(item.index))
    row.Col2:SetText(Util.ShortName(r.killer))
    row.Col3:SetText(tostring(r.kills))
    row.Col4:SetText(tostring(r.killingBlows))
    row.Col5:SetText(r.lastVictim and string.format("%s (%s)", Util.ShortName(r.lastVictim), date("%Y-%m-%d", r.lastAt)) or "")
    row:SetScript("OnClick", nil)
    row:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(r.killer, 1, 0.82, 0)
        GameTooltip:AddLine(string.format(L["Spittables killed: %d"], r.kills), 1, 1, 1)
        GameTooltip:AddLine(string.format(L["Killing blows: %d"], r.killingBlows), 1, 1, 1)
        if r.claimed > 0 then
            GameTooltip:AddLine(string.format(L["Claimed manually: %d"], r.claimed), 0.7, 0.7, 0.7)
        end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", GameTooltip_Hide)
end

function ScoreboardTab:Build(parent)
    self.summary = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    self.summary:SetPoint("TOPLEFT", 6, -2)

    local body = CreateFrame("Frame", nil, parent)
    body:SetPoint("TOPLEFT", 0, -28)
    body:SetPoint("BOTTOMRIGHT")
    self.table = ns.UI.CreateTable(body, {
        { title = "#", width = 30, justify = "RIGHT" },
        { title = L["Member"], width = 150 },
        { title = L["Kills"], width = 60, justify = "RIGHT" },
        { title = L["Killing blows"], width = 90, justify = "RIGHT" },
        { title = L["Last kill"], width = 230 },
    }, initRow)
end

function ScoreboardTab:Refresh()
    if not self.table then return end
    local items = {}
    for _, r in ipairs(Data:Scoreboard()) do
        items[#items + 1] = { row = r }
    end
    self.summary:SetText(string.format(L["Spittables killed by the guild: %d"], Data:TotalKills()))
    self.table.SetData(items, L["No spittables killed yet. Go get them!"])
end
