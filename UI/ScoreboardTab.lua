-- Spitlist: the "Scoreboard" tab: spittable kills per guild member.

local _, ns = ...
local Util, Data, L, Theme = ns.Util, ns.Data, ns.L, ns.Theme

local ScoreboardTab = {}
ns.UI:RegisterTab("scoreboard", ScoreboardTab)

local function initRow(row, item)
    local r = item.row
    -- the leader gets the frog crown
    row.Col1:SetText(item.index == 1 and Theme.InlineIcon(Theme.ICON_FROG, 16) or tostring(item.index))
    row.Col1:SetTextColor(Theme.RGB("reed"))
    row.Col2:SetText(Util.ShortName(r.killer))
    row.Col2:SetTextColor(Theme.RGB(item.index == 1 and "lily" or "belly"))
    row.Col3:SetText(tostring(r.kills))
    row.Col4:SetText(tostring(r.killingBlows))
    row.Col5:SetText(r.lastVictim and string.format("%s (%s)", Util.ShortName(r.lastVictim), date("%Y-%m-%d", r.lastAt)) or "")
    row:SetScript("OnClick", nil)
    row:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(r.killer, Theme.RGB("lily"))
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
    self.summary = Theme.Text(parent, "GameFontNormal", "belly")
    self.summary:SetPoint("TOPLEFT", 6, -2)
    self.today = Theme.Text(parent, "GameFontNormal", "lily")
    self.today:SetPoint("TOPRIGHT", -6, -2)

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
    self.summary:SetText(string.format(L["Spittables squashed by the guild: %d"], Data:TotalKills()))
    local champ = Data:Scoreboard(GetServerTime() - 86400)[1]
    self.today:SetText(champ and string.format(L["Frog of the day: %s (%d)"], Util.ShortName(champ.killer), champ.kills) or "")
    self.table.SetData(items, L["No spittables squashed yet. Hop to it!"])
end
