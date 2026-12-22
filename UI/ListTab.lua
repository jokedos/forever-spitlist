-- Spitlist: the "Spitlist" tab: searchable list of entries with a right-click menu per row.

local _, ns = ...
local Util, Data, L, Theme = ns.Util, ns.Data, ns.L, ns.Theme

local ListTab = {}
ns.UI:RegisterTab("list", ListTab)

local function formatDate(t)
    return t and date("%Y-%m-%d", t) or ""
end

local function showRowMenu(row)
    local entry = row.spitEntry
    if not entry or not MenuUtil then return end
    MenuUtil.CreateContextMenu(row, function(_, root)
        root:CreateTitle(Util.DisplayName(entry.first, entry.surname))
        if ns.Permissions:CanLocalModify(entry) then
            root:CreateButton(L["Edit reason…"], function() ns.Dialogs:ShowEdit(entry) end)
            root:CreateButton(L["Remove from Spitlist"], function() ns.Dialogs:ShowRemove(entry) end)
        end
        root:CreateButton(L["I killed them (claim)"], function() ns:ClaimKill(entry.key) end)
    end)
end

local function initRow(row, item)
    local e = item.entry
    row.spitEntry = e
    row.Col1:SetText(ns.Notify.ColoredName(Util.DisplayName(e.first, e.surname), e.class))
    row.Col2:SetText(e.reason)
    row.Col2:SetTextColor(Theme.RGB("belly"))
    row.Col3:SetText(Util.ShortName(e.addedBy))
    row.Col3:SetTextColor(Theme.RGB("reed"))
    row.Col4:SetText(formatDate(e.addedAt))
    row.Col4:SetTextColor(Theme.RGB("reed"))
    row.Col5:SetText(item.kills > 0 and tostring(item.kills) or "")
    row.Col5:SetTextColor(Theme.RGB("tongue"))

    row:SetScript("OnClick", function(self, button)
        if button == "RightButton" then showRowMenu(self) end
    end)
    row:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(Util.DisplayName(e.first, e.surname), Theme.RGB("lily"))
        GameTooltip:AddLine(e.reason, 1, 1, 1, true)
        GameTooltip:AddLine(string.format(L["Added by %s on %s"], Util.ShortName(e.addedBy), formatDate(e.addedAt)), 0.7, 0.7, 0.7)
        if e.updatedAt ~= e.addedAt then
            local changed = string.format(L["Last changed by %s on %s"], Util.ShortName(e.updatedBy), formatDate(e.updatedAt))
            GameTooltip:AddLine(changed, 0.7, 0.7, 0.7)
        end
        GameTooltip:AddLine(string.format(L["Killed %d times"], item.kills), 0.7, 0.7, 0.7)
        GameTooltip:AddLine(L["Right-click for options"], 0.5, 0.5, 0.5)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", GameTooltip_Hide)
end

function ListTab:Build(parent)
    local search = CreateFrame("EditBox", nil, parent, "SearchBoxTemplate")
    search:SetSize(200, 20)
    search:SetPoint("TOPLEFT", 6, 0)
    search:HookScript("OnTextChanged", function() ListTab:Refresh() end)
    self.search = search

    local add = Theme.CreateButton(parent, L["+ Add player"], 130, 22)
    add:SetPoint("TOPRIGHT", 0, 0)
    add:SetScript("OnClick", function() ns.Dialogs:ShowAddByName() end)

    self.count = Theme.Text(parent, "GameFontNormalSmall", "reed")
    self.count:SetPoint("LEFT", search, "RIGHT", 12, 0)

    local body = CreateFrame("Frame", nil, parent)
    body:SetPoint("TOPLEFT", 0, -28)
    body:SetPoint("BOTTOMRIGHT")
    self.table = ns.UI.CreateTable(body, {
        { title = L["Name"], width = 120 },
        { title = L["Reason"], width = 250 },
        { title = L["Added by"], width = 95 },
        { title = L["Date"], width = 72 },
        { title = L["Kills"], width = 40, justify = "RIGHT" },
    }, initRow)
end

function ListTab:Refresh()
    if not self.table then return end
    local filter = self.search and self.search:GetText() or ""
    filter = filter ~= "" and Util.Lower(filter) or nil
    local kills = Data:KillCountsByVictim()
    local items = {}
    for _, e in ipairs(Data:List()) do
        if not filter
            or e.key:find(filter, 1, true)
            or Util.Lower(e.reason):find(filter, 1, true)
            or Util.Lower(e.addedBy):find(filter, 1, true) then
            items[#items + 1] = { entry = e, kills = kills[e.key] or 0 }
        end
    end
    table.sort(items, function(a, b) return a.entry.addedAt > b.entry.addedAt end)
    self.count:SetText(string.format(L["%d players listed"], Data:Count()))
    local emptyText = L["No one on the Spitlist yet.\nTarget a player and click the frog button, or right-click their portrait."]
    self.table.SetData(items, Data.store and emptyText or L["Waiting for guild data…"])
end
