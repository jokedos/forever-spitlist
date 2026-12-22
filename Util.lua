-- Spitlist: pure helpers (no WoW API calls) so they can be unit-tested outside the game.

local _, ns = ...

local Util = {}
ns.Util = Util

local strbyte, strsub, strchar, strformat = string.byte, string.sub, string.char, string.format

-- ASCII-only case conversion. string.lower/upper follow the client's C locale and
-- could rewrite bytes inside UTF-8 letters, giving different keys on different clients.
local function lowerChar(c) return strchar(strbyte(c) + 32) end
local function upperChar(c) return strchar(strbyte(c) - 32) end

local function strlower(s) return (s:gsub("[A-Z]", lowerChar)) end
local function strupper(s) return (s:gsub("[a-z]", upperChar)) end
Util.Lower, Util.Upper = strlower, strupper
local tconcat, tostring, type = table.concat, tostring, type

Util.MAX_REASON_CHARS = 140
Util.MAX_NAME_BYTES = 48
Util.MAX_REALM_BYTES = 48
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
---------------------------------------------------------------------------

--- Realm names are stored the way GetNormalizedRealmName() returns them: no spaces or hyphens.
function Util.NormalizeRealm(realm)
    if type(realm) ~= "string" then return nil end
    realm = realm:gsub("[ \t%-]", "")
    if realm == "" then return nil end
    return realm
end

--- "gANKmaster" -> "Gankmaster". Only ASCII letters change case (the client's
--- strupper/strlower behave the same way), which is enough for consistent keys.
function Util.Capitalize(name)
    local first = strbyte(name, 1)
    if not first then return name end
    if first < 0x80 then
        return strupper(strsub(name, 1, 1)) .. strlower(strsub(name, 2))
    end
    local size = (first < 0xE0 and 2) or (first < 0xF0 and 3) or 4
    return strsub(name, 1, size) .. strlower(strsub(name, size + 1))
end

-- Explicit byte ranges instead of %d/%p/%s: those classes depend on the client's
-- C locale, and on Windows they can match UTF-8 bytes of letters like "ä".
local NAME_FORBIDDEN = "[\1-\64\91-\96\123-\127]"   -- ASCII that isn't a letter
local REALM_FORBIDDEN = "[\1-\32%-|\127]"             -- control, space, hyphen, pipe

function Util.IsValidName(name)
    return type(name) == "string"
        and #name >= 2 and #name <= Util.MAX_NAME_BYTES
        and not name:find(NAME_FORBIDDEN)
end

function Util.IsValidRealm(realm)
    return type(realm) == "string"
        and #realm >= 1 and #realm <= Util.MAX_REALM_BYTES
        and not realm:find(REALM_FORBIDDEN)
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
--- textures), invisible characters, brackets and quotes, and spaces around the hyphen.
--- "[|cffc41f3bGank|r] - Doom Howl" -> "Gank-Doom Howl"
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

--- Splits "Name-Realm" (or "Name") into a capitalized name and a normalized realm.
function Util.SplitFullName(full, defaultRealm)
    if type(full) ~= "string" then return nil end
    full = Util.Trim(full)
    local name, realm = full:match("^([^%-]+)%-(.+)$")
    if not name then
        name, realm = full, defaultRealm
    end
    if name == "" then return nil end
    return Util.Capitalize(name), Util.NormalizeRealm(realm)
end

function Util.FullName(name, realm)
    return name .. "-" .. realm
end

--- Case-insensitive lookup key for a character.
function Util.Key(name, realm)
    return strlower(name .. "-" .. realm)
end

function Util.KeyFromFull(full, defaultRealm)
    local name, realm = Util.SplitFullName(full, defaultRealm)
    if name and realm then
        return Util.Key(name, realm)
    end
end

function Util.IsValidFullName(full)
    if type(full) ~= "string" then return false end
    local name, realm = full:match("^([^%-]+)%-(.+)$")
    return Util.IsValidName(name) and Util.IsValidRealm(realm)
end

function Util.SameName(a, b)
    return type(a) == "string" and type(b) == "string" and strlower(a) == strlower(b)
end

--- "Gankmaster-Realm" -> "Gankmaster"
function Util.ShortName(full)
    if type(full) ~= "string" then return "?" end
    return full:match("^([^%-]+)") or full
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
        e.key, e.name, e.realm, e.class or "", e.reason or "",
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
    return strlower(killer) .. ":" .. strformat("%d", at) .. ":" .. victimKey
end
