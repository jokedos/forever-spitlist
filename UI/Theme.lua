-- Spitlist: the Community Frog theme. Palette, icons and small widget helpers
-- shared by all UI code, so the whole look can be changed in one place.

local _, ns = ...

local Theme = {}
ns.Theme = Theme

Theme.GUILD_NAME = "Community Frog"

-- Textures that ship with the game client (verify in game; swap here if one is missing).
Theme.ICON_FROG = "Interface\\Icons\\Spell_Shaman_Hex"      -- the Hex frog: our mascot
Theme.ICON_SPIT = "Interface\\Icons\\Spell_Nature_Acid_01"  -- marks spitlisted players
Theme.WHITE = "Interface\\Buttons\\WHITE8x8"
Theme.ROUND_MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

-- Swamp palette (r, g, b)
Theme.colors = {
    pond     = { 0.05, 0.09, 0.06 }, -- window background
    murk     = { 0.08, 0.14, 0.09 }, -- panels, inactive tabs
    moss     = { 0.30, 0.52, 0.20 }, -- borders, active tab
    lily     = { 0.55, 0.82, 0.32 }, -- accents, headers
    belly    = { 0.93, 0.95, 0.80 }, -- main text
    reed     = { 0.62, 0.68, 0.55 }, -- secondary text
    tongue   = { 0.96, 0.45, 0.55 }, -- warnings, spitlist markers
}

function Theme.RGB(name)
    local c = Theme.colors[name]
    return c[1], c[2], c[3]
end

function Theme.Hex(name)
    local r, g, b = Theme.RGB(name)
    return string.format("ff%02x%02x%02x", r * 255, g * 255, b * 255)
end

--- Wraps text in a palette color for chat / font strings.
function Theme.Color(name, text)
    return "|c" .. Theme.Hex(name) .. text .. "|r"
end

--- Inline icon for chat lines: |Tpath:size|t
function Theme.InlineIcon(path, size)
    return "|T" .. path .. ":" .. (size or 14) .. ":" .. (size or 14) .. ":0:0:64:64:5:59:5:59|t"
end

-- Chat prefix used by ns:Print (frog icon + green name)
ns.CHAT_PREFIX = Theme.InlineIcon(Theme.ICON_FROG, 14) .. " " .. Theme.Color("lily", "Spitlist") .. ": "

Theme.TAGLINES = {
    "Keep the pond clean.",
    "Ribbit responsibly.",
    "Spit first, ask questions never.",
    "Hop on, hop off, spit on.",
    "Not all who croak are friends.",
    "One frog's lily pad is another frog's spittoon.",
}

function Theme.RandomTagline()
    return Theme.TAGLINES[math.random(#Theme.TAGLINES)]
end

---------------------------------------------------------------------------
-- Widget helpers
---------------------------------------------------------------------------

--- Flat backdrop: solid fill + 1px border. Frame must inherit BackdropTemplate.
function Theme.ApplyBackdrop(frame, bg, border, alpha)
    frame:SetBackdrop({ bgFile = Theme.WHITE, edgeFile = Theme.WHITE, edgeSize = 1 })
    local r, g, b = Theme.RGB(bg or "pond")
    frame:SetBackdropColor(r, g, b, alpha or 0.96)
    frame:SetBackdropBorderColor(Theme.RGB(border or "moss"))
end

--- Vertical gradient on a texture, top -> bottom. Silently falls back to a flat color.
function Theme.Gradient(texture, top, bottom, topAlpha, bottomAlpha)
    texture:SetTexture(Theme.WHITE)
    local tr, tg, tb = Theme.RGB(top)
    local br, bg, bb = Theme.RGB(bottom)
    local ok = CreateColor and pcall(texture.SetGradient, texture, "VERTICAL",
        CreateColor(br, bg, bb, bottomAlpha or 1), CreateColor(tr, tg, tb, topAlpha or 1))
    if not ok then texture:SetVertexColor(tr, tg, tb, topAlpha or 1) end
end

--- Round, masked icon (portrait style).
function Theme.RoundIcon(parent, path, size, layer)
    local tex = parent:CreateTexture(nil, layer or "ARTWORK")
    tex:SetSize(size, size)
    tex:SetTexture(path)
    local mask = parent:CreateMaskTexture()
    mask:SetAllPoints(tex)
    mask:SetTexture(Theme.ROUND_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    tex:AddMaskTexture(mask)
    return tex
end

--- Flat themed button. `button:SetActive(bool)` gives the "selected tab" look.
function Theme.CreateButton(parent, text, width, height)
    local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    b:SetSize(width or 110, height or 22)
    Theme.ApplyBackdrop(b, "murk", "moss", 1)
    local label = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    label:SetPoint("CENTER")
    label:SetText(text)
    label:SetTextColor(Theme.RGB("belly"))
    b.label = label

    local function paint(self)
        if self.active then
            self:SetBackdropColor(Theme.RGB("moss"))
            self:SetBackdropBorderColor(Theme.RGB("lily"))
        elseif self:IsMouseOver() and self:IsEnabled() then
            local r, g, bl = Theme.RGB("moss")
            self:SetBackdropColor(r, g, bl, 0.55)
            self:SetBackdropBorderColor(Theme.RGB("lily"))
        else
            self:SetBackdropColor(Theme.RGB("murk"))
            self:SetBackdropBorderColor(Theme.RGB("moss"))
        end
    end
    b:SetScript("OnEnter", paint)
    b:SetScript("OnLeave", paint)
    b:SetScript("OnMouseDown", function(self) self.label:SetPoint("CENTER", 1, -1) end)
    b:SetScript("OnMouseUp", function(self) self.label:SetPoint("CENTER") end)
    function b:SetActive(active)
        self.active = active
        paint(self)
    end
    function b:SetText(t) self.label:SetText(t) end
    return b
end

--- Themed font string.
function Theme.Text(parent, template, colorName, layer)
    local fs = parent:CreateFontString(nil, layer or "OVERLAY", template or "GameFontHighlight")
    fs:SetTextColor(Theme.RGB(colorName or "belly"))
    return fs
end
