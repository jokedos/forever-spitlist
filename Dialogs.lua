-- Spitlist: StaticPopup dialogs (reason prompt, add by name, remove confirmation).
--
-- The edit box text is captured on every keystroke (EditBoxOnTextChanged) into the
-- dialog's data table. Newer clients can clear the edit box before OnAccept runs,
-- so reading it in OnAccept is not reliable.

local _, ns = ...
local Util, L = ns.Util, ns.L

local Dialogs = {}
ns.Dialogs = Dialogs

-- StaticPopup's edit box field was renamed across client versions.
local function editBoxOf(dialog)
    if dialog.GetEditBox then return dialog:GetEditBox() end
    return dialog.editBox or dialog.EditBox
end

local function textOf(dialog, data)
    if data and data.text then return data.text end
    local box = editBoxOf(dialog)
    return box and box:GetText() or ""
end

local common = {
    button1 = ACCEPT,
    button2 = CANCEL,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3, -- avoid the shared popup slots that cause taint
}

--- Defines a dialog. For edit-box dialogs, `def.accept(text, data)` does the work,
--- `def.initialText(data)` pre-fills the box.
local function define(name, def)
    for k, v in pairs(common) do
        if def[k] == nil then def[k] = v end
    end
    if def.hasEditBox then
        local accept, initialText = def.accept, def.initialText
        def.accept, def.initialText = nil, nil
        def.OnShow = function(self, data)
            local text = initialText and initialText(data) or ""
            if data then data.text = text end
            local box = editBoxOf(self)
            if box then
                box:SetText(text)
                box:HighlightText()
                box:SetFocus()
            end
        end
        def.EditBoxOnTextChanged = function(box, data)
            if data then data.text = box:GetText() end
        end
        def.OnAccept = function(self, data)
            accept(textOf(self, data), data)
        end
        def.EditBoxOnEnterPressed = function(box, data)
            if data then data.text = box:GetText() end
            accept(data and data.text or box:GetText(), data)
            StaticPopup_Hide(name)
        end
        def.EditBoxOnEscapePressed = function()
            StaticPopup_Hide(name)
        end
    end
    StaticPopupDialogs[name] = def
end

-- Reason prompt for adding a known player. data = { name, realm, class }
define("SPITLIST_ADD", {
    text = L["Add %s to the Spitlist.\nReason:"],
    hasEditBox = true,
    maxLetters = Util.MAX_REASON_CHARS,
    editBoxWidth = 280,
    accept = function(text, data)
        ns:AddPlayer(data.name, data.realm, text, data.class)
    end,
})

-- Edit the reason of an existing entry. data = { key, reason }
define("SPITLIST_EDIT", {
    text = L["New reason for %s:"],
    hasEditBox = true,
    maxLetters = Util.MAX_REASON_CHARS,
    editBoxWidth = 280,
    initialText = function(data) return data and data.reason or "" end,
    accept = function(text, data)
        ns:EditReason(data.key, text)
    end,
})

-- Step 1 of adding someone who isn't targeted: ask for the name.
define("SPITLIST_ADD_NAME", {
    text = L["Character name to add (Name or Name-Realm):"],
    hasEditBox = true,
    maxLetters = 64,
    accept = function(text)
        -- open the reason popup after this one has closed
        C_Timer.After(0, function() Dialogs:ShowAddByText(text) end)
    end,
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
    text = Util.Trim(text or "")
    local name, realm = ns:ResolveName(text)
    ns:Debug("add by name: input=%q bytes=[%s] name=%s realm=%s playerRealm=%s",
        text, table.concat({ text:byte(1, -1) }, " "), tostring(name), tostring(realm), tostring(ns.playerRealm))
    if not name or not realm or not Util.IsValidName(name) or not Util.IsValidRealm(realm) then
        local why = not realm and L["your realm isn't known yet, try Name-Realm"]
            or (name and not Util.IsValidName(name)) and string.format(L["\"%s\" has characters a name can't have"], name)
            or L["the realm part looks wrong"]
        ns:Print("|cffff6060" .. string.format(L["\"%s\" isn't a valid character name (%s)."], text, why) .. "|r")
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
    StaticPopup_Show("SPITLIST_ADD_NAME", nil, nil, {})
end

function Dialogs:ShowEdit(entry)
    StaticPopup_Show("SPITLIST_EDIT", entry.name, nil, { key = entry.key, reason = entry.reason })
end

function Dialogs:ShowRemove(entry)
    StaticPopup_Show("SPITLIST_REMOVE", entry.name, nil, { key = entry.key })
end
