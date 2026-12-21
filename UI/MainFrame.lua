-- Spitlist: the main window (tabs: Spitlist | Scoreboard) and a small table widget
-- built on the modern ScrollBox list.

local _, ns = ...
local L = ns.L

local UI = { tabs = {}, dirty = {} }
ns.UI = UI

local FRAME_NAME = "SpitlistMainFrame"
local ROW_HEIGHT = 20
local COLUMN_GAP = 6

---------------------------------------------------------------------------
-- Table widget
---------------------------------------------------------------------------

--- columns = { { title, width, justify }, ... } (max 5)
--- initRow(row, data) fills row.Col1..Col5 and may set scripts.
function UI.CreateTable(parent, columns, initRow)
    local header = CreateFrame("Frame", nil, parent)
    header:SetPoint("TOPLEFT")
    header:SetPoint("TOPRIGHT", -20, 0)
    header:SetHeight(18)

    local x = 4
    for _, col in ipairs(columns) do
        local fs = header:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        fs:SetPoint("LEFT", header, "LEFT", x, 0)
        fs:SetWidth(col.width)
        fs:SetJustifyH(col.justify or "LEFT")
        fs:SetText(col.title)
        x = x + col.width + COLUMN_GAP
    end

    local scrollBox = CreateFrame("Frame", nil, parent, "WowScrollBoxList")
    scrollBox:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -2)
    scrollBox:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -20, 0)

    local scrollBar = CreateFrame("EventFrame", nil, parent, "MinimalScrollBar")
    scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 6, 0)
    scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 6, 0)

    local view = CreateScrollBoxListLinearView()
    view:SetElementExtent(ROW_HEIGHT)
    view:SetElementInitializer("SpitlistRowTemplate", function(row, data)
        if not row.spitlistLayout then
            row.spitlistLayout = true
            local cx = 4
            for i = 1, 5 do
                local fs = row["Col" .. i]
                local col = columns[i]
                if col then
                    fs:ClearAllPoints()
                    fs:SetPoint("LEFT", row, "LEFT", cx, 0)
                    fs:SetWidth(col.width)
                    fs:SetJustifyH(col.justify or "LEFT")
                    fs:Show()
                    cx = cx + col.width + COLUMN_GAP
                else
                    fs:Hide()
                end
            end
            row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        end
        row.Stripe:SetShown(data.index % 2 == 0)
        initRow(row, data)
    end)
    ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)

    local empty = parent:CreateFontString(nil, "OVERLAY", "GameFontDisableLarge")
    empty:SetPoint("CENTER", scrollBox, "CENTER")
    empty:SetWidth(420)

    local widget = {}
    function widget.SetData(list, emptyText)
        for i, item in ipairs(list) do item.index = i end
        scrollBox:SetDataProvider(CreateDataProvider(list), ScrollBoxConstants.RetainScrollPosition)
        empty:SetText(emptyText or "")
        empty:SetShown(#list == 0)
    end
    return widget
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------

local function createWindow()
    local f = CreateFrame("Frame", FRAME_NAME, UIParent, "BasicFrameTemplateWithInset")
    f:SetSize(660, 460)
    f:SetPoint("CENTER")
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:Hide()
    tinsert(UISpecialFrames, FRAME_NAME) -- close with Escape

    local title = f.TitleText or f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    if not f.TitleText then title:SetPoint("TOP", 0, -5) end
    title:SetText("Spitlist")

    f.tabButtons = {}
    local function addTabButton(key, label, anchor)
        local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        b:SetSize(110, 22)
        if anchor then
            b:SetPoint("LEFT", anchor, "RIGHT", 4, 0)
        else
            b:SetPoint("TOPLEFT", 12, -30)
        end
        b:SetText(label)
        b:SetScript("OnClick", function() UI:Show(key) end)
        f.tabButtons[key] = b
        return b
    end
    local first = addTabButton("list", L["Spitlist"])
    addTabButton("scoreboard", L["Scoreboard"], first)

    local settings = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    settings:SetSize(90, 22)
    settings:SetPoint("TOPRIGHT", -12, -30)
    settings:SetText(L["Settings"])
    settings:SetScript("OnClick", function() ns.SettingsPanel:Open() end)

    f.content = CreateFrame("Frame", nil, f)
    f.content:SetPoint("TOPLEFT", 14, -60)
    f.content:SetPoint("BOTTOMRIGHT", -12, 12)

    f:SetScript("OnShow", function() UI:RefreshVisible() end)
    return f
end

function UI:GetFrame()
    if not self.frame then
        self.frame = createWindow()
        for key, tab in pairs(self.tabs) do
            tab.frame = CreateFrame("Frame", nil, self.frame.content)
            tab.frame:SetAllPoints()
            tab.frame:Hide()
            tab:Build(tab.frame)
            self.dirty[key] = true
        end
    end
    return self.frame
end

function UI:RegisterTab(key, tab)
    self.tabs[key] = tab
end

function UI:Show(key)
    local f = self:GetFrame()
    key = key or self.current or "list"
    self.current = key
    for k, tab in pairs(self.tabs) do
        tab.frame:SetShown(k == key)
        f.tabButtons[k]:SetEnabled(k ~= key)
    end
    f:Show()
    self:RefreshVisible()
end

function UI:Toggle(key)
    local f = self:GetFrame()
    if f:IsShown() and (key == nil or key == self.current) then
        f:Hide()
    else
        self:Show(key)
    end
end

--- Marks tabs dirty; only the visible one is rebuilt right away.
function UI:Invalidate(...)
    for i = 1, select("#", ...) do self.dirty[select(i, ...)] = true end
    self:RefreshVisible()
end

function UI:RefreshVisible()
    local f = self.frame
    if not f or not f:IsShown() then return end
    local tab = self.tabs[self.current]
    if tab and self.dirty[self.current] then
        self.dirty[self.current] = false
        tab:Refresh()
    end
end

function UI:Init()
    ns:On("ENTRIES_CHANGED", function() UI:Invalidate("list") end)
    ns:On("KILLS_CHANGED", function() UI:Invalidate("list", "scoreboard") end)
    ns:On("STORE_READY", function() UI:Invalidate("list", "scoreboard") end)
end
