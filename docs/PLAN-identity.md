# Plan: player identity on WoW: Forever (names, not realms)

Status: **implemented in v0.5.0** (2026-12-22).
Decisions: clean break (option A); exact matching, so a surname-less entry matches only surname-less characters; built without the diagnostics release, but `/spitlist debug` logs raw sender and roster names for verification.

## Problem

Adding a player only works when they're on your layer. The root cause is not layering itself: the addon models players as `Name-Realm`, the retail convention, and Forever doesn't work that way.

**What we know (sources at the bottom):**

| Fact | Source | Confidence |
|---|---|---|
| Players don't pick realms; they play on regional *ruleset megaservers* | press | medium |
| Characters have a **first name plus an optional surname**, e.g. "Mitcheril Kaelius", shown with a space | addon author's testing, press | medium |
| **`UnitName(unit)` returns the surname as its second value**, where retail returns the realm ("Elroy", "Jenkins") | warcraft.wiki.gg (Forever 1.60.2 API data) | medium-high |
| Hidden **backend realms** still exist under each ruleset (e.g. "ClassicBetaPvP", "ClassicBetaPvP2"), each with its own layers | addon author's testing | low-medium |
| Players on different backend realms can still whisper, group and send addon whispers to each other | addon author's testing | low-medium |
| Player GUIDs are permanent per character | warcraft.wiki.gg | high (retail); unverified on Forever |
| Unclear: whether the first name alone is unique, or only first + surname | sources disagree | unknown |

**What the current code does with this (reproduced in a test):**

| Input for "Elroy Jenkins" | Stored as | Result |
|---|---|---|
| Frog button / right-click, same layer | `elroy-jenkins` (surname used as the realm) | works by accident |
| Typed "Elroy Jenkins" (other layer) | — | rejected: a name can't contain a space |
| Typed "Elroy" (other layer) | `elroy-forever` | a different key: never matches the real player |

Senders of addon messages and whispers, and names in the guild roster, go through the same `Name-Realm` parsing. A backend-realm suffix, or a missing one, can also break sync permissions and whisper replies between guild mates on different backend realms.

## Goal

Any player can be added **by their character name** ("Elroy" or "Elroy Jenkins"), from anywhere, and is recognized everywhere: portrait, nameplate, tooltip, group, whisper, kill. Layers and backend realms play no part.

## Design

### 1. Identity = Forever name, realm dropped

A player is identified by **first name + optional surname**. The realm is no longer part of identity.

```lua
entry = {
  key     = "elroy jenkins",  -- lower(first) .. " " .. lower(surname); "elroy" when no surname is known
  first   = "Elroy",
  surname = "Jenkins",        -- optional
  guid    = "Player-…",       -- optional: recorded when added from a unit; helps later matching
  ...                         -- reason, addedBy, timestamps, deleted: unchanged
}
```

- **Display:** "Elroy Jenkins".
- **Actors** (`addedBy`, `updatedBy`, `killer`) use the same format, so the rest of the data model keeps working.
- **Kills:** the id becomes `killerKey:time:victimKey`. Same shape as now, new keys.

### 2. One parser for every name the addon sees

`Util.ParseCharacter(text)` replaces `SplitFullName`/`ResolveName` everywhere:
- typed and pasted names,
- unit API results,
- whisper and addon-message senders,
- guild roster names,
- honor-kill chat lines.

Rules:
- Run `CleanNameInput` first, as today: strips color codes, brackets and invisible characters.
- **Strip a trailing `-Something`**: on Forever that can only be a backend-realm suffix. Hyphens aren't allowed in names.
- **Split on the first space:** `first`, `surname`.
- **Validate each part:** letters only, 2–12 letters for the first name, and a sensible length for the surname. Both are capitalized ASCII-only, as now.
- For unit APIs, use `UnitName(unit)` → `first, surname` directly; never treat the second value as a realm.

### 3. Matching: surname optional

Typing only a first name must still work, but first names may not be unique. Proposed rules:

| Entry has | Matches a player named |
|---|---|
| First + surname | exactly that first + surname (case-insensitive) |
| First name only | **any** player with that first name, and the marker says "Elroy (no surname known)" |

**Upgrade on sight:** when a first-name-only entry is matched on a unit that has a surname, the person who added it is offered "Elroy is Elroy Jenkins: update the entry?". Done silently, it could pin the wrong Elroy if first names aren't unique.

`Data:IsListed(first, surname)` implements this with two lookups: the exact key, then the first name alone.

### 4. Comms and permissions

- **Raw sender kept for replies:** every received message keeps the exact sender string from `CHAT_MSG_ADDON` and uses it as the whisper target for `HI`/`SYNC` replies. The normalized identity is only for comparing, so a reply always reaches a guild mate, whatever their backend realm.
- **Impersonation checks** (`ENTRY.updatedBy == sender`, `KILL.killer == sender`) compare parsed identities. If the sender string carries no surname, the check compares first names only.
- **Roster and rank permissions** are keyed by the same identity.

### 5. Migration of existing data

Existing keys look like `name-x`, where `x` is either a surname (added via portrait/menu) or your detected realm / "Forever" (typed). Two options:

- **A. Clean break (recommended; it's only test data so far):**
  - Bump `ns.PROTOCOL` to 2 and `DB_VERSION` to 2.
  - Drop old entries and kills; old clients ignore new messages and are told to update.
  - Everyone installs the new version at the same time.
- **B. Best-effort migration:**
  - If `x` equals the detected realm, `"Forever"`, or a known backend-realm name, treat it as having no surname.
  - Otherwise treat `x` as the surname.
  - Each client migrates locally, and the next sync spreads the result. A wrong guess (a surname that happens to equal a realm name) produces a stray entry.

### 6. Diagnostics first (v0.4.1, small)

Before the rewrite, gather the facts we're still guessing. Add `/spl whois`, which prints for your **target**:
- `UnitName`, `UnitFullName`, `UnitGUID`,
- `GetPlayerInfoByGUID(guid)` (name / realm fields),
- `GetNormalizedRealmName()`.

And with `/spl debug` on, log the **raw** sender strings of addon messages, whispers and guild roster names.

**Test session:** two guild mates, ideally on different layers or backend realms:
1. `/spl whois` on a target **with** a surname and one **without**.
2. Each of you sends `/spl sync` once and notes the logged sender strings.
3. Note what "Copy Character Name" puts on the clipboard.
4. Check whether two characters can share a first name, from the character creation screen or a `/who`.

These answers fix the open points: sender formats, surname uniqueness, and whether the GUID is worth storing.

### 7. Implementation steps (v0.5.0)

1. `Util`: `ParseCharacter`, identity key, display name. Unit tests for every format: "Elroy", "Elroy Jenkins", "elroy jenkins", "Elroy-ClassicBetaPvP2", "Elroy Jenkins-ClassicBetaPvP2", pasted junk.
2. `Data`: new entry fields; `IsListed(first, surname)` with the first-name fallback; validation of the new fields; kill ids. Unit tests, including convergence.
3. Replace every `Name-Realm` call site. There are about 20: `Actions`, `Menu`, `UnitIcons`, `Nameplates`, `Tooltip`, `Notify`, `AutoSpit`, `Kills`, `Permissions`, `Comm`, `Core`. Remove `DetectRealm` / `FALLBACK_REALM`.
4. `Comm`: keep the raw sender for replies; identity-based checks; protocol 2.
5. Migration (option A or B) in `Core.migrate`.
6. UI: show "First Surname"; show "(any surname)" for first-name-only entries; the "is this the same player?" upgrade prompt.
7. Docs: README (adding by name), ARCHITECTURE (data model, identity), CHANGELOG.
8. In-game test with two people on different layers: add by name from another layer → the marker shows when you meet them; sync works both ways.

## Open questions for you

1. **Migration:** clean break (A) or best-effort migration (B)?
2. **First-name-only entries:** match any player with that first name (as above), or require the surname whenever one exists?
3. Can you run the diagnostic session (section 6) with a guild mate before the rewrite? It removes most of the guesswork.

## Sources

- [Forever Layer Hop: addon documentation on backend realms and first-name/surname names (CurseForge)](https://www.curseforge.com/wow/addons/forever-layer-hop)
- [UnitName API: Forever returns the surname instead of the realm (warcraft.wiki.gg)](https://warcraft.wiki.gg/wiki/API_UnitFullName)
- [GetRealmName API (warcraft.wiki.gg)](https://warcraft.wiki.gg/wiki/API_GetNormalizedRealmName)
- [GUID (warcraft.wiki.gg)](https://warcraft.wiki.gg/wiki/GUID)
- [World of Warcraft: Forever will not have realms (Out of Games)](https://outof.games/news/9961-world-of-warcraft-forever-will-not-have-realms-big-changes-to-server-systems/)
- [Layering breaks the PvP ruleset (Blizzard forums)](https://us.forums.blizzard.com/en/wow/t/layering-breaks-the-pvp-ruleset/2390353)
- [What's going on with layering in WoW: Forever? (Wowhead)](https://www.wowhead.com/forever/news/whats-going-on-with-layering-in-wow-forever-383412)
