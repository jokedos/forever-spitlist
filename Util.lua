-- Spitlist: pure helpers (no WoW API calls) so they can be unit-tested outside the game.

local _, ns = ...

local Util = {}
ns.Util = Util

local strbyte, strsub, strchar, strformat = string.byte, string.sub, string.char, string.format

-- Locale-independent case conversion. string.lower/upper follow the client's C locale
-- and could rewrite bytes inside UTF-8 letters, giving different keys on different
-- clients. Keys use ASCII-only folding (unchanged since v1.0.0, so keys stay compatible);
-- Util.Capitalize additionally handles the UTF-8 Latin-1 letters À..þ.
local function lowerChar(c) return strchar(strbyte(c) + 32) end
local function upperChar(c) return strchar(strbyte(c) - 32) end
local function lowerLatin1(c)  -- Ä (C3 84) -> ä (C3 A4); U+00D7 × is not a letter
    local b = strbyte(c)
    if b == 0x97 then return nil end
    return "\195" .. strchar(b + 32)
end
local function upperLatin1(c)  -- ä (C3 A4) -> Ä (C3 84); U+00F7 ÷ is not a letter
    local b = strbyte(c)
    if b == 0xB7 then return nil end
    return "\195" .. strchar(b - 32)
end

local function strlower(s) return (s:gsub("[A-Z]", lowerChar)) end
local function strupper(s) return (s:gsub("[a-z]", upperChar)) end
Util.Lower, Util.Upper = strlower, strupper
local tconcat, tostring, type = table.concat, tostring, type

Util.MAX_REASON_CHARS = 140
Util.MAX_NAME_BYTES = 48
Util.HASH_MOD = 2147483647 -- 2^31 - 1, keeps all arithmetic exact in Lua 5.1 doubles

---------------------------------------------------------------------------
-- Text
---------------------------------------------------------------------------

-- Text helpers use explicit ASCII byte ranges, never %s/%c: those classes follow
-- the client's C locale and can match bytes inside UTF-8 letters (ä, ö, ...).
local SPACE = "[ \t\r\n]"
local CONTROL = "[\1-\31\127]"

function Util.Trim(s)
    return (s:gsub("^" .. SPACE .. "+", ""):gsub(SPACE .. "+$", ""))
end

--- Number of UTF-8 characters in `s`.
function Util.Utf8Len(s)
    local _, count = s:gsub("[^\128-\191]", "")
    return count
end

--- Cuts `s` to at most `maxChars` UTF-8 characters without splitting a character.
function Util.Utf8Truncate(s, maxChars)
    local count, i, len = 0, 1, #s
    while i <= len do
        local c = strbyte(s, i)
        local size = (c < 0x80 and 1) or (c < 0xE0 and 2) or (c < 0xF0 and 3) or 4
        count = count + 1
        if count > maxChars then
            return strsub(s, 1, i - 1)
        end
        i = i + size
    end
    return s
end

--- Makes user/peer text safe to print: removes UI escape sequences ("|"),
--- control characters and repeated whitespace, then caps the length.
function Util.SanitizeText(s, maxChars)
    if type(s) ~= "string" then return "" end
    s = s:gsub("|", ""):gsub(CONTROL, " "):gsub(" +", " ")
    s = Util.Trim(s)
    return Util.Utf8Truncate(s, maxChars or Util.MAX_REASON_CHARS)
end

---------------------------------------------------------------------------
-- Character names
--
-- WoW: Forever has no player-facing realms. A character is identified by a first
-- name plus an optional surname ("Elroy Jenkins"), unique per region. There are
-- hidden backend realms, so names from the client may carry a "-BackendRealm"
-- suffix; it is stripped and never part of the identity.
---------------------------------------------------------------------------

--- Forever's naming rule: first letter capital, the rest lowercase ("äTSCH" -> "Ätsch").
--- Server-provided names already look like this; typed names are brought into the
--- same form so they produce the same key. Handles ASCII and Latin-1 accented letters.
function Util.Capitalize(part)
    local b = strbyte(part, 1)
    if not b then return part end
    local size = (b < 0x80 and 1) or (b < 0xE0 and 2) or (b < 0xF0 and 3) or 4
    local head, rest = strsub(part, 1, size), strsub(part, size + 1)
    head = head:gsub("[a-z]", upperChar):gsub("\195([\160-\190])", upperLatin1)
    rest = rest:gsub("[A-Z]", lowerChar):gsub("\195([\128-\158])", lowerLatin1)
    return head .. rest
end

-- Explicit byte ranges instead of %d/%p/%s: those classes depend on the client's
-- C locale, and on Windows they can match UTF-8 bytes of letters like "ä".
local NAME_FORBIDDEN = "[\1-\64\91-\96\123-\127]"   -- ASCII that isn't a letter

--- A first name or a surname: letters only (any script), 2..MAX_NAME_BYTES bytes.
function Util.IsValidNamePart(part)
    return type(part) == "string"
        and #part >= 2 and #part <= Util.MAX_NAME_BYTES
        and not part:find(NAME_FORBIDDEN)
end

-- Invisible / odd characters that copy-paste can drag along (UTF-8 byte sequences).
local INVISIBLE = {
    "\194\160",                 -- no-break space (U+00A0)
    "\226\128[\128-\143]",      -- en/em/thin/zero-width spaces, ZWJ/ZWNJ, LRM/RLM (U+2000-200F)
    "\226\128[\168-\175]",      -- line/paragraph separators, bidi embeddings (U+2028-202F)
    "\226\129[\160-\175]",      -- word joiner, invisible operators (U+2060-206F)
    "\239\187\191",             -- byte order mark (U+FEFF)
}

--- Cleans a typed or pasted character name: strips UI escape codes (colors, links,
--- textures), invisible characters, brackets and quotes, and spaces around a hyphen.
--- "[|cffc41f3bElroy|r Jenkins] - Some Realm" -> "Elroy Jenkins-Some Realm"
function Util.CleanNameInput(s)
    if type(s) ~= "string" then return "" end
    s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
        :gsub("|H.-|h", ""):gsub("|h", "")
        :gsub("|T.-|t", ""):gsub("|A.-|a", ""):gsub("|n", " ")
    for _, pattern in ipairs(INVISIBLE) do
        s = s:gsub(pattern, " ")
    end
    s = s:gsub("[%[%]\"]", "")
    s = s:gsub("[ \t\r\n]*%-[ \t\r\n]*", "-")
    return Util.Trim(s)
end

--- The one parser for every name the addon sees (typed, pasted, chat/addon senders,
--- guild roster, kill messages). Returns first, surname (surname may be nil), or nil.
---   "Elroy" | "Elroy Jenkins" | "elroy jenkins" | "Elroy Jenkins-BackendRealm"
function Util.ParseCharacter(text)
    text = Util.CleanNameInput(text)
    text = text:match("^([^%-]*)") or ""      -- drop a "-BackendRealm" suffix
    text = Util.Trim(text):gsub(" +", " ")
    if text == "" then return nil end
    local first, surname = text:match("^([^ ]+) ([^ ]+)$")
    if not first then
        if text:find(" ", 1, true) then return nil end -- more than two words
        first = text
    end
    if not Util.IsValidNamePart(first) then return nil end
    if surname and not Util.IsValidNamePart(surname) then return nil end
    return Util.Capitalize(first), surname and Util.Capitalize(surname) or nil
end

--- Case-insensitive identity key: "elroy jenkins", or "elroy" without a surname.
function Util.CharacterKey(first, surname)
    if surname then return strlower(first .. " " .. surname) end
    return strlower(first)
end

function Util.DisplayName(first, surname)
    if surname then return first .. " " .. surname end
    return first
end

function Util.KeyFromText(text)
    local first, surname = Util.ParseCharacter(text)
    if first then return Util.CharacterKey(first, surname) end
end

--- Is `text` a usable character name (used to validate actor names from peers)?
function Util.IsValidCharacter(text)
    return Util.ParseCharacter(text) ~= nil
end

--- Lenient "same person" check for comparing a message sender with a name inside
--- the message: chat/addon senders may omit the surname, so when either side has
--- no surname, matching first names are enough. Never used to match list entries.
function Util.SameCharacter(a, b)
    local af, as = Util.ParseCharacter(a)
    local bf, bs = Util.ParseCharacter(b)
    if not af or not bf then return false end
    if strlower(af) ~= strlower(bf) then return false end
    return as == nil or bs == nil or strlower(as) == strlower(bs)
end

--- Clean display form of any name string ("Elroy Jenkins-Realm" -> "Elroy Jenkins").
function Util.ShortName(text)
    local first, surname = Util.ParseCharacter(text)
    if first then return Util.DisplayName(first, surname) end
    return type(text) == "string" and text or "?"
end

---------------------------------------------------------------------------
-- Hashing (order-independent bucket digests for sync)
---------------------------------------------------------------------------

function Util.Hash(s)
    local h, mod = 0, Util.HASH_MOD
    for i = 1, #s do
        h = (h * 31 + strbyte(s, i)) % mod
    end
    return h
end

local SEP = "\031"

function Util.EntrySig(e)
    return tconcat({
        e.key, e.first, e.surname or "", e.class or "", e.reason or "",
        e.addedBy or "", tostring(e.addedAt or 0),
        e.updatedBy or "", tostring(e.updatedAt or 0),
        e.deleted and "1" or "0",
    }, SEP)
end

function Util.KillSig(k)
    return tconcat({
        k.id, k.killer, k.victim, k.victimName, tostring(k.at),
        k.kb and "1" or "0", k.claimed and "1" or "0", k.zone or "",
    }, SEP)
end

---------------------------------------------------------------------------
-- Versions ("v1.2.3" or "1.2.3")
---------------------------------------------------------------------------

function Util.ParseVersion(v)
    if type(v) ~= "string" then return nil end
    local a, b, c = v:match("^v?(%d+)%.(%d+)%.(%d+)")
    if not a then return nil end
    return { tonumber(a), tonumber(b), tonumber(c) }
end

--- Returns -1, 0 or 1; nil if either version can't be parsed (e.g. dev builds).
function Util.CompareVersions(x, y)
    local a, b = Util.ParseVersion(x), Util.ParseVersion(y)
    if not a or not b then return nil end
    for i = 1, 3 do
        if a[i] ~= b[i] then
            return a[i] < b[i] and -1 or 1
        end
    end
    return 0
end

function Util.KillId(killer, at, victimKey)
    local killerKey = Util.KeyFromText(killer) or strlower(killer)
    return killerKey .. ":" .. strformat("%d", at) .. ":" .. victimKey
end
