-- Spitlist: the main window (tabs: Spitlist | Scoreboard) and a small table widget
-- built on the modern ScrollBox list.

local _, ns = ...
local L, Theme = ns.L, ns.Theme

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

    local underline = header:CreateTexture(nil, "ARTWORK")
    underline:SetPoint("BOTTOMLEFT")
    underline:SetPoint("BOTTOMRIGHT")
    underline:SetHeight(1)
    underline:SetColorTexture(Theme.RGB("moss"))

    local x = 4
    for _, col in ipairs(columns) do
        local fs = Theme.Text(header, "GameFontNormalSmall", "lily")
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

    local empty = Theme.Text(parent, "GameFontNormalLarge", "reed")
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
    local f = CreateFrame("Frame", FRAME_NAME, UIParent, "BackdropTemplate")
    f:SetSize(680, 480)
    f:SetPoint("CENTER")
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:Hide()
    tinsert(UISpecialFrames, FRAME_NAME) -- close with Escape
    Theme.ApplyBackdrop(f, "pond", "moss", 0.97)

    -- header band with a swampy gradient
    local band = f:CreateTexture(nil, "BACKGROUND", nil, 1)
    band:SetPoint("TOPLEFT", 1, -1)
    band:SetPoint("TOPRIGHT", -1, -1)
    band:SetHeight(58)
    Theme.Gradient(band, "moss", "pond", 0.55, 0)

    -- the frog mascot in a lily-green ring, peeking over the top edge
    local ring = Theme.RoundIcon(f, Theme.WHITE, 62, "OVERLAY")
    ring:SetPoint("TOPLEFT", 7, 17)
    ring:SetVertexColor(Theme.RGB("lily"))
    local frog = Theme.RoundIcon(f, Theme.ICON_FROG, 56, "OVERLAY")
    frog:SetDrawLayer("OVERLAY", 2)
    frog:SetPoint("CENTER", ring, "CENTER")

    local title = Theme.Text(f, "GameFontNormalHuge", "lily")
    title:SetPoint("TOPLEFT", 76, -10)
    title:SetText("Spitlist")
    local subtitle = Theme.Text(f, "GameFontHighlightSmall", "reed")
    subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 1, -3)
    f.subtitle = subtitle

    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 2, 2)

    f.tabButtons = {}
    local function addTabButton(key, label, anchor)
        local b = Theme.CreateButton(f, label, 120, 24)
        if anchor then
            b:SetPoint("LEFT", anchor, "RIGHT", 6, 0)
        else
            b:SetPoint("TOPLEFT", 14, -66)
        end
        b:SetScript("OnClick", function() UI:Show(key) end)
        f.tabButtons[key] = b
        return b
    end
    local first = addTabButton("list", L["Spitlist"])
    addTabButton("scoreboard", L["Top Spitters"], first)

    local settings = Theme.CreateButton(f, L["Settings"], 90, 24)
    settings:SetPoint("TOPRIGHT", -14, -66)
    settings:SetScript("OnClick", function() ns.SettingsPanel:Open() end)

    local divider = f:CreateTexture(nil, "ARTWORK")
    divider:SetPoint("TOPLEFT", 14, -96)
    divider:SetPoint("TOPRIGHT", -14, -96)
    divider:SetHeight(1)
    divider:SetColorTexture(Theme.RGB("moss"))

    f.content = CreateFrame("Frame", nil, f)
    f.content:SetPoint("TOPLEFT", 16, -106)
    f.content:SetPoint("BOTTOMRIGHT", -14, 30)

    local footer = Theme.Text(f, "GameFontDisableSmall", "reed")
    footer:SetPoint("BOTTOMLEFT", 16, 10)
    footer:SetText(Theme.Color("lily", Theme.GUILD_NAME) .. "  ·  " .. L["guild-shared, ribbit-certified"])

    f:SetScript("OnShow", function(self)
        self.subtitle:SetText(L[Theme.RandomTagline()])
        UI:RefreshVisible()
    end)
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
        f.tabButtons[k]:SetActive(k == key)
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
