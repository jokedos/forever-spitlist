-- Spitlist: options panel in the game's Settings window (Esc > Options > AddOns > Spitlist).

local _, ns = ...
local L = ns.L

local SettingsPanel = {}
ns.SettingsPanel = SettingsPanel

local OPTIONS = {
    { key = "notify", label = "Show a chat message when a guild mate changes the list" },
    { key = "notifySound", label = "Play a sound when someone is added" },
    { key = "showReason", label = "Include the reason in chat messages" },
    { key = "killNotify", label = "Show a chat message when a spitlisted player is killed" },
    { key = "dailyChampion", label = "Show today's top spitter when you log in" },
    { key = "tooltip", label = "Show the reason on player tooltips" },
    { key = "unitIcons", label = "Show a spit marker on the portraits of spitlisted players" },
    { key = "nameplateMarker", label = "Mark spitlisted players' nameplates (friendly plates: Shift+V)" },
    { key = "quickAddButton", label = "Show a frog quick-add button on other players' portraits" },
    { key = "groupWarn", label = "Warn when a spitlisted player joins your group" },
    { key = "whisperWarn", label = "Warn on whispers and invites from spitlisted players" },
    { key = "autoSpit", label = "Automatically /spit on spitlisted players you focus" },
    { key = "autoSpitOnTarget", label = "... also when you target them" },
}

local function build()
    local panel = CreateFrame("Frame")
    panel.name = "Spitlist"

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText(ns.Theme.InlineIcon(ns.Theme.ICON_FROG, 20) .. " " .. ns.Theme.Color("lily", "Spitlist")
        .. "  " .. ns.Theme.Color("reed", ns.Theme.GUILD_NAME .. " · " .. (ns.version or "")))

    local y = -50
    panel.checks = {}
    for _, opt in ipairs(OPTIONS) do
        local cb = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
        cb:SetPoint("TOPLEFT", 16, y)
        local label = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        label:SetPoint("LEFT", cb, "RIGHT", 4, 0)
        label:SetText(L[opt.label])
        cb:SetScript("OnClick", function(self)
            SpitlistDB.settings[opt.key] = self:GetChecked() and true or false
            ns:Fire("SETTINGS_CHANGED", opt.key)
        end)
        panel.checks[opt.key] = cb
        y = y - 28
    end

    local cdLabel = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    cdLabel:SetPoint("TOPLEFT", 20, y - 8)
    cdLabel:SetText(L["Minutes between auto-spits on the same player:"])
    local cd = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
    cd:SetSize(40, 20)
    cd:SetPoint("LEFT", cdLabel, "RIGHT", 10, 0)
    cd:SetAutoFocus(false)
    cd:SetNumeric(true)
    cd:SetMaxLetters(3)
    local function saveCooldown(self)
        local minutes = tonumber(self:GetText()) or 5
        SpitlistDB.settings.spitCooldown = math.max(1, minutes) * 60
        self:SetText(tostring(SpitlistDB.settings.spitCooldown / 60))
        self:ClearFocus()
    end
    cd:SetScript("OnEnterPressed", saveCooldown)
    cd:SetScript("OnEditFocusLost", saveCooldown)
    panel.cooldown = cd

    local help = panel:CreateFontString(nil, "ARTWORK", "GameFontDisable")
    help:SetPoint("TOPLEFT", 16, y - 50)
    help:SetWidth(560)
    help:SetJustifyH("LEFT")
    help:SetText(L["Commands: /spitlist (window), /spitlist add <name> [reason], /spitlist remove <name>, "
        .. "/spitlist check <name>, /spitlist claim <name>, /spitlist top, /spitlist sync"])

    panel:SetScript("OnShow", function()
        for key, cb in pairs(panel.checks) do
            cb:SetChecked(SpitlistDB.settings[key])
        end
        cd:SetText(tostring(math.floor(SpitlistDB.settings.spitCooldown / 60)))
    end)
    return panel
end

function SettingsPanel:Init()
    self.panel = build()
    if Settings and Settings.RegisterCanvasLayoutCategory then
        self.category = Settings.RegisterCanvasLayoutCategory(self.panel, "Spitlist")
        Settings.RegisterAddOnCategory(self.category)
    end
end

function SettingsPanel:Open()
    if self.category and Settings.OpenToCategory then
        Settings.OpenToCategory(self.category:GetID())
    else
        ns:Print(L["Open Esc > Options > AddOns > Spitlist."])
    end
end
