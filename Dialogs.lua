-- Spitlist: StaticPopup dialogs (reason prompt, add by name, remove confirmation).

local _, ns = ...
local Util, L = ns.Util, ns.L

local Dialogs = {}
ns.Dialogs = Dialogs

-- StaticPopup's edit box field was renamed across client versions.
local function editBoxOf(dialog)
    if dialog.GetEditBox then return dialog:GetEditBox() end
    return dialog.editBox or dialog.EditBox
end

local function acceptFromEditBox(editBox)
    local dialog = editBox:GetParent()
    local info = StaticPopupDialogs[dialog.which]
    if info and info.OnAccept then
        info.OnAccept(dialog, dialog.data)
    end
    dialog:Hide()
end

local function hideFromEditBox(editBox)
    editBox:GetParent():Hide()
end

local common = {
    button1 = ACCEPT,
    button2 = CANCEL,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3, -- avoid the shared popup slots that cause taint
}

local function define(name, def)
    for k, v in pairs(common) do
        if def[k] == nil then def[k] = v end
    end
    StaticPopupDialogs[name] = def
end

-- Reason prompt for adding a known player. data = { name, realm, class }
define("SPITLIST_ADD", {
    text = L["Add %s to the Spitlist.\nReason:"],
    hasEditBox = true,
    maxLetters = Util.MAX_REASON_CHARS,
    editBoxWidth = 280,
    OnShow = function(self)
        local box = editBoxOf(self)
        box:SetText("")
        box:SetFocus()
    end,
    OnAccept = function(self, data)
        ns:AddPlayer(data.name, data.realm, editBoxOf(self):GetText(), data.class)
    end,
    EditBoxOnEnterPressed = acceptFromEditBox,
    EditBoxOnEscapePressed = hideFromEditBox,
})

-- Edit the reason of an existing entry. data = { key, reason }
define("SPITLIST_EDIT", {
    text = L["New reason for %s:"],
    hasEditBox = true,
    maxLetters = Util.MAX_REASON_CHARS,
    editBoxWidth = 280,
    OnShow = function(self, data)
        local box = editBoxOf(self)
        box:SetText(data and data.reason or "")
        box:HighlightText()
        box:SetFocus()
    end,
    OnAccept = function(self, data)
        ns:EditReason(data.key, editBoxOf(self):GetText())
    end,
    EditBoxOnEnterPressed = acceptFromEditBox,
    EditBoxOnEscapePressed = hideFromEditBox,
})

-- Step 1 of adding someone who isn't targeted: ask for the name.
define("SPITLIST_ADD_NAME", {
    text = L["Character name to add (Name or Name-Realm):"],
    hasEditBox = true,
    maxLetters = 64,
    OnShow = function(self)
        local box = editBoxOf(self)
        box:SetText("")
        box:SetFocus()
    end,
    OnAccept = function(self)
        local text = editBoxOf(self):GetText()
        -- show the next popup after this one has closed
        C_Timer.After(0, function() Dialogs:ShowAddByText(text) end)
    end,
    EditBoxOnEnterPressed = acceptFromEditBox,
    EditBoxOnEscapePressed = hideFromEditBox,
})

define("SPITLIST_REMOVE", {
    text = L["Remove %s from the Spitlist?"],
    button1 = YES,
    button2 = NO,
    OnAccept = function(_, data)
        ns:RemovePlayer(data.key)
    end,
})

function Dialogs:ShowAdd(name, realm, class)
    local data = { name = name, realm = realm, class = class }
    StaticPopup_Show("SPITLIST_ADD", Util.FullName(name, realm), nil, data)
end

function Dialogs:ShowAddByText(text)
    local name, realm = ns:ResolveName(text or "")
    if not name or not realm or not Util.IsValidName(name) then
        ns:Print("|cffff6060" .. L["That isn't a valid character name."] .. "|r")
        return
    end
    local existing = ns.Data:IsListed(name, realm)
    if existing then
        ns:Print(string.format(L["%s is already on the Spitlist."], existing.name))
        return
    end
    self:ShowAdd(name, realm)
end

function Dialogs:ShowAddByName()
    StaticPopup_Show("SPITLIST_ADD_NAME")
end

function Dialogs:ShowEdit(entry)
    StaticPopup_Show("SPITLIST_EDIT", entry.name, nil, { key = entry.key, reason = entry.reason })
end

function Dialogs:ShowRemove(entry)
    StaticPopup_Show("SPITLIST_REMOVE", entry.name, nil, { key = entry.key })
end
