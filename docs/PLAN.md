# Spitlist — WoW: Forever guild addon — Implementation plan

Status: **implemented** (2026-12-22). Decisions are in section 10. Current docs: [ARCHITECTURE.md](ARCHITECTURE.md), [DEVELOPMENT.md](DEVELOPMENT.md).

> **Where the implementation differs from this plan:**
> - **Slash command:** `/spitlist` and `/spl`, not `/spit`. `/spit` is the game's own emote, and taking it over would break it.
> - **Repo layout:** the repo root *is* the addon folder (common practice with the BigWigs packager). `.pkgmeta` leaves dev files out of releases.
> - **Live messages:** one `ENTRY` message (record with a `deleted` flag) replaces `ADD`/`UPD`/`DEL`.
> - **Sync:** `HELLO`/`HI`/`SYNCING`/`SYNC` with 16-bucket digests replaces the "max timestamp" delta. A timestamp delta misses records that were made earlier but never received.
> - **Removal rank:** a constant (`ns.OFFICER_MAX_RANK`), not a setting, so every client accepts the same changes.
> - **Libraries are committed** in `Libs/` (2026-12-22), so the repo can be cloned straight into AddOns and updated with `git pull`. `.pkgmeta` has no externals.
> - **Libraries:** AceComm + AceSerializer only, no AceDB or AceGUI. Settings use the native Settings panel. The minimap button is the built-in addon compartment; no LibDBIcon.

## 1. Goal

A guild-shared "spitlist": a list of players the guild wants to remember for bad reasons.

- Any guild member with the addon can add a player with a **reason**.
- The list is **synced** between all guild members who run the addon.
- Players on the list are **marked in the UI**.
- **Right-click a player's unit frame** (portrait / "character bubble") → "Add to Spitlist…" → prompt for a reason.
- Entries **never expire**.
- Guild members with the addon get a **chat notification** when someone is added.

## 2. Key research findings (read this first)

### 2.1 WoW: Forever is *not* Classic Era under the hood

This is the most important finding, because it decides which APIs we use.

| Item | Value | Confidence |
|---|---|---|
| Launch | 4 Nov 2026, level cap 60 | High |
| Client/UI base | **Modern "Mainline" UI** sharing most of the 12.1.x (Midnight) APIs. Internal game type "Camelot". | High (Blizzard addon-dev post, cited by several sites) |
| TOC `## Interface:` | `16001` (build 1.60.x) | Medium. Check in game: `/dump select(4, GetBuildInfo())` |
| TOC file name | `Spitlist_Forever.toc` (game type `forever`, alias `camelot`). Questie moved to this. | Medium |
| AddOns folder | `World of Warcraft\_forever_\Interface\AddOns\` | Low (sources disagree). Check locally. |
| Classic Era addons | Do **not** load. Classic Era code samples (UIDropDownMenu hooks, `OnTooltipSetUnit`) are the wrong reference. | High |
| Lua | Modified Lua 5.1. No `require`, `io`, `os`, `goto`, bit operators. | High |

So we write a **modern retail-style addon** and treat Midnight's addon restrictions as active.

### 2.2 Midnight addon restrictions ("secret values") that affect us

- Some APIs return **secret values** in restricted situations: in combat, in encounters, M+ and PvP, and on "communication-restricted" maps such as dungeons and raids. Our code is tainted (all addon code is), so comparing a secret, testing it as a boolean, using it as a table key, or taking its length **throws a Lua error**.
- `UnitName(unit)` can be secret when unit identity is restricted (non-player units in combat; players in PvP). Beta reports say names may be secret on Forever more often than that.
  → **Rule: every value from `UnitName`, `UnitGUID`, or unit tooltip data goes through `issecretvalue()` before we look it up in our list.** If it is secret, skip the marking silently. Our marking is a convenience, not combat logic.
- `C_ChatInfo.SendAddonMessage` **never accepts secret arguments**. It can also return `Enum.SendAddonMessageResult.AddOnMessageLockdown` (11), which is new in 12.0, in restricted contexts.
  → **Rule: outgoing messages go into a queue. On lockdown or throttle we keep them and retry later** (on `PLAYER_REGEN_ENABLED`, on zone change, or on a timer).
- The combat log is unavailable. We don't need it.
- **Trial and Veteran accounts cannot send addon messages** on Forever (patch 1.60.1). They can still *receive*, but cannot add or sync from their side. We document this.

### 2.3 Addon messaging facts (`C_ChatInfo.SendAddonMessage`)

- Prefix ≤ 16 chars, registered with `C_ChatInfo.RegisterAddonMessagePrefix`. Messages arrive in the `CHAT_MSG_ADDON` event.
- Message ≤ **255 bytes**, no NUL bytes.
- Channels we use: `GUILD` (broadcast) and `WHISPER` (targeted sync replies).
- Throttle: about **10 messages of burst per prefix, refilling 1 per second**. Whispers outside instances are not throttled. The server can disconnect clients that flood several prefixes at once.
- The return value only means "enqueued", not delivered.
- → Use **AceComm-3.0**. It splits messages longer than 255 bytes into chunks and paces them with **ChatThrottleLib**. We still handle the lockdown result ourselves (see 2.2).

### 2.4 Right-click menus: the new `Menu` API

Since 11.0 the retail UI uses `Blizzard_Menu`, and Forever inherits it. The old way of hooking `UIDropDownMenu` / `UnitPopup` is obsolete and causes taint.

```lua
Menu.ModifyMenu("MENU_UNIT_TARGET", function(owner, rootDescription, contextData)
    rootDescription:CreateDivider()
    rootDescription:CreateTitle("Spitlist")
    rootDescription:CreateButton("Add to Spitlist…", function()
        Spitlist:PromptAdd(contextData.name, contextData.server, contextData.unit)
    end)
end)
```

- Menu tags have the form `MENU_UNIT_<TYPE>`. **v1 hooks unit-frame menus only:** `MENU_UNIT_TARGET`, `MENU_UNIT_FOCUS`, `MENU_UNIT_PLAYER`, `MENU_UNIT_PARTY`, `MENU_UNIT_RAID_PLAYER`, `MENU_UNIT_ENEMY_PLAYER`. Chat-name (`MENU_UNIT_FRIEND`) and guild-roster menus can be added later by adding one line each to the tag table.
  **To verify in game:** open each menu and run `Menu.PrintOpenMenuTags()`. Then keep the real list in one table.
- `contextData` normally carries `unit`, `name`, `server`, `which`. We show the entry only when the target is a player (`UnitIsPlayer(unit)`, or a name without a unit, as with chat names). We hide it for ourselves and show "Already on Spitlist (view)" for existing entries.
- The guide says inserting elements this way does not taint Blizzard's handlers.

### 2.5 Other UI APIs

- **Reason prompt:** `StaticPopupDialogs["SPITLIST_ADD"]` with `hasEditBox = true`, `maxLetters = 140`, and OnAccept / EditBox OnEnterPressed. It is a standard, taint-safe pattern.
- **Tooltip marking:** `TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, fn)`, the modern replacement for `OnTooltipSetUnit`. *Not confirmed on Forever yet.* We probe for it at load and fall back to `GameTooltip:HookScript("OnTooltipSetUnit")` if it's missing.
- **List window:** native `ScrollBox` + `CreateScrollBoxListLinearView` (the modern list widget) inside a `ButtonFrameTemplate` / `PortraitFrameTemplate`-style frame. No AceGUI is needed.
- **Minimap / launcher:** `## AddonCompartmentFunc` in the TOC (the built-in addon compartment button), plus optional LibDataBroker + LibDBIcon.
- **Chat output:** `DEFAULT_CHAT_FRAME:AddMessage(...)`. Player names are made clickable with `|Hplayer:Name-Realm|h[Name]|h`.
- **Saved data:** TOC `## SavedVariables: SpitlistDB`. We use AceDB-3.0 for profile/defaults handling, or a small hand-rolled defaults merge.

## 3. Feature spec

### 3.1 Adding a player

Entry points:
1. Right-click a unit frame (target, focus, party, raid) → **"Add to Spitlist…"**
2. `/spit add <Name[-Realm]> <reason>`
3. "+ Add" button in the list window (name + reason fields).

Flow: dialog "Add **Name-Realm** to Spitlist. Reason:" → (validate: non-empty, ≤140 chars, not already listed) → save locally → broadcast `ADD` to guild → local confirmation line.

If the player is already listed, the dialog offers "Update reason" instead.

### 3.2 Marking listed players

| Where | How |
|---|---|
| Addon list window | Every row: class-colored name, reason, added by, date. "Spit" icon. Search/filter box. |
| Unit tooltips | Extra red line: `Spitlist: <reason> (by X, 12 Dec)` |
| Target / focus frame | Small red icon anchored to the portrait while a listed player is targeted (`PLAYER_TARGET_CHANGED`) |
| Group join warning | When a listed player joins your party or raid (`GROUP_ROSTER_UPDATE`) → chat warning + optional sound |
| Whisper / invite warning | Optional: when a listed player whispers you or invites you to a group, show a chat line (we never block anything) |
| *Later, not v1:* chat names, nameplates | Chat icon via a message filter; nameplates are the riskiest under secret-value rules |

All lookups go through `Spitlist:IsListed(name, realm)` with `issecretvalue` guards.

### 3.3 Removing / editing

- "Remove" button in the list window and `/spit remove <name>`.
- Removal creates a **tombstone** (`deleted = true`), so the deletion also syncs. Tombstones are **kept forever** too: purging them would let a guild mate who was offline for months sync the removed entry back. They're a few bytes each.
- Entries never expire.
- **Permission (decided):** **everyone can add**. Only the original adder, or a guild rank at or above a configurable threshold (default: officer ranks), can remove. Receivers enforce this too: they check the sender's guild rank with `C_GuildInfo` / guild roster data and ignore unauthorized removes.

### 3.4 Notifications

On receiving an `ADD` from a guild mate:
```
[Spitlist] Bob added Gankmaster-Realm: "ninja looted the BRD lava run chest"
```
Settings: on/off, sound on/off, show reason on/off. Sync backfill (entries arriving during login sync) gives **one summary line** ("12 new entries synced"), not one line per entry.

### 3.5 Slash commands

`/spitlist` or `/spl` (toggle window), `/spitlist add`, `/spitlist remove`, `/spitlist check <name>`, `/spitlist claim <name>`, `/spitlist top` (scoreboard), `/spitlist sync` (force sync), `/spitlist config`. (`/spit` is the built-in emote.)

### 3.6 Auto-spit on focus

When you set a spitlisted player as your **focus**, your character automatically does the `/spit` emote on them.

```lua
-- PLAYER_FOCUS_CHANGED
local name, realm = UnitName("focus")
if not name or issecretvalue(name) or not UnitIsPlayer("focus") then return end
if Spitlist:IsListed(name, realm) and not Spitlist:OnSpitCooldown(name, realm) then
    local emote = C_ChatInfo.PerformEmote or DoEmote   -- DoEmote deprecated since 12.0
    emote("SPIT", name)
end
```

- `DoEmote` **does not require a hardware event**, so it can run from an event handler. Server throttle ~0.25 s.
- Emotes target your *target* by default. The API's second argument is a **name**, not a unit token like `"focus"`. **To verify:** that `DoEmote("SPIT", focusName)` spits on the focus even when it isn't your target. Fallback if it doesn't work: trigger on `PLAYER_TARGET_CHANGED` instead.
- **Cooldown per player:** 5 minutes by default, so re-focusing doesn't spam. Spam emotes could get *you* reported.
- Skips silently when the name is a secret value (combat/PvP restrictions) or when the emote returns `restricted`.
- Settings: on/off (**default on**), cooldown length, also-on-target (default off).

### 3.7 Spittable kill scoreboard

A scoreboard of how many spitlisted players ("spittables") each guild member has killed. Only members who run the addon are counted, because each client reports its own kills.

**Detecting kills without the combat log.** Midnight removed `COMBAT_LOG_EVENT_UNFILTERED` for addons, so we use two other signals and de-duplicate them:

| Signal | What it tells us | Counts as |
|---|---|---|
| `PARTY_KILL` (attackerGUID, targetGUID) | Fires on killing blows by you or your party. We count it when attacker = `UnitGUID("player")` or your pet. Victim name via `GetPlayerInfoByGUID(targetGUID)`. | **Killing blow** |
| `CHAT_MSG_COMBAT_HONOR_GAIN` | `"%s dies, honorable kill Rank: %s ..."` → parse victim name (pattern built from the localized `COMBATLOG_HONORGAIN` global, not a hardcoded English string) | **Kill** (honorable-kill credit; you contributed) |

- A kill is recorded when the victim is **on the spitlist at the time of the kill**.
- A killing blow also counts as a kill. Both signals for the same victim within ~10 s merge into one record.
- Several guild mates who kill the same spittable together each get credit for a kill. Only one gets the killing blow.
- Every name goes through `issecretvalue()` first. If the victim is hidden, the kill isn't counted.

**Caveats, to verify in game (high priority):**
- One source says Forever's PvP rank system is a renown faction, so it's **unconfirmed whether the honor-kill chat line fires** in world PvP on Forever. One report says it's hidden in battlegrounds.
- `PARTY_KILL` is confirmed in 12.x by the MobInfo2 addon. It still has to be tested against **players** on Forever, and `GetPlayerInfoByGUID` may return secrets in PvP.
- If neither signal names the victim, the fallback is a **manual "I killed them" button**, marked as *claimed* in the scoreboard, plus `PLAYER_PVP_KILLS_CHANGED` as a hint that a kill just happened while a spittable was targeted. We decide after testing.

**Trust:** counts are self-reported. Someone could edit their SavedVariables to cheat. That's acceptable for a guild fun board.

**UI:**
- New **"Scoreboard" tab** in the main window: rank, member, kills, killing blows, last kill (victim + date). Sortable.
- On the spitlist tab, each entry shows **"killed N times"**.
- Guild notification on a kill: `[Spitlist] Alice killed Gankmaster! (Alice: 7 spittables)`. Uses the same notify settings as adds.
- All-time totals, never reset (same "forever" rule as entries).

## 4. Data model

```lua
SpitlistDB = {
  version = 1,
  guilds = {
    ["<GuildName>-<Realm>"] = {       -- data is scoped per guild
      entries = {
        ["Gankmaster-Realm"] = {        -- key: normalized "Name-Realm"
          name = "Gankmaster", realm = "Realm",
          class = "ROGUE",              -- optional, when known
          reason = "ninja looted ...",
          addedBy = "Bob-Realm",
          addedAt = 1766300000,         -- GetServerTime()
          updatedBy = "Bob-Realm",
          updatedAt = 1766300000,       -- last-writer-wins clock
          deleted = false,              -- tombstone
        },
      },
      kills = {                         -- append-only kill log, synced like entries
        ["Alice-Realm:1766300123:Gankmaster-Realm"] = {   -- id = killer:time:victim
          killer = "Alice-Realm",
          victim = "Gankmaster-Realm",
          at = 1766300123,              -- GetServerTime()
          killingBlow = true,
          claimed = false,              -- true for manual fallback entries
          zone = "Stranglethorn Vale",
        },
      },
    },
  },
  spitCooldowns = {},                   -- per-character, not synced
  settings = { notify = true, sound = true, tooltip = true, targetIcon = true, groupWarn = true, removeRank = 1,
               autoSpit = true, autoSpitOnTarget = false, spitCooldown = 300 },
}
```

- The scoreboard is **computed** from the kill log (count per killer), never stored as totals. Syncing stays a simple union of records, and duplicates are impossible because the id is unique.
- The kill log only grows. Even hundreds of kills are a few tens of KB.

- **Name normalization:** we always store `Name-Realm`. A name without a realm gets `GetNormalizedRealmName()`, and the name gets proper capitalization. This one helper is used everywhere.
- **Conflict rule:** for the same key, the version with the higher `updatedAt` wins. On a tie, the lexically larger `updatedBy` wins. The rule is deterministic, so every client converges.
- Server time (`GetServerTime()`) avoids local clock drift.

## 5. Sync protocol (prefix `SPITLIST`, via AceComm)

Messages are serialized with `C_EncodingUtil.SerializeCBOR` + `CompressString` + `EncodeBase64`, which are native in 12.x. *Verify these exist on Forever.* The fallback is LibSerialize + LibDeflate.

| Msg | Channel | Payload | Purpose |
|---|---|---|---|
| `HELLO` | GUILD | `{proto, addonVersion, count, maxUpdatedAt, digest}` | Sent ~10 s after login (and on `/spit sync`) |
| `REQ` | WHISPER | `{since}` | "I'm behind, send me what changed after `since`" |
| `DATA` | WHISPER | `{entries = {...}}` (chunked by AceComm) | Delta reply |
| `ADD` / `UPD` / `DEL` | GUILD | one entry | Live change broadcast → triggers notification |
| `KILL` | GUILD | one kill record | Live kill broadcast → scoreboard update + notification |

`HELLO` carries a separate `maxAt` for the kill log, and `REQ`/`DATA` carry both collections. Kill records merge by id: union, no conflicts. A received `KILL` is accepted only if the sender **is** the `killer`, so nobody can credit kills to someone else.

Flow:
1. A logs in → broadcasts `HELLO`.
2. Each peer B compares. If B has newer data (`B.maxUpdatedAt > A.maxUpdatedAt`, or the digests differ), B waits a **random 1–5 s jitter**. If nobody else has answered by then, B whispers `DATA` (entries since A's `maxUpdatedAt`). This avoids 30 guild mates all replying at once.
3. If A sees from a `HELLO` that a peer is ahead, A sends `REQ` to that peer.
4. Every received entry goes through the same `Merge(entry)` function (LWW + permission check for deletes).

Safety:
- Accept only messages from `GUILD`, or from `WHISPER` senders that are in our guild roster.
- Validate every field (types, lengths, name format). Ignore unknown protocol versions, but tell the user when a newer addon version exists.
- Cap reasons at 140 chars and strip `|` escape sequences, so a malicious sender can't inject links or textures into chat.

## 6. Project structure

```
forever-spitlist/
├─ Spitlist/                    -- the addon folder that ships
│  ├─ Spitlist_Forever.toc
│  ├─ embeds.xml                -- loads Libs
│  ├─ Libs/                     -- LibStub, CallbackHandler, AceAddon, AceDB, AceComm, AceConsole,
│  │                               AceEvent, AceTimer, ChatThrottleLib, (LibDataBroker, LibDBIcon)
│  ├─ Locales/enUS.lua
│  ├─ Core.lua                  -- AceAddon init, events, slash commands, settings
│  ├─ Util.lua                  -- name normalization, secret guards, text sanitizing
│  ├─ Data.lua                  -- DB access, Add/Remove/IsListed, Merge (pure logic)
│  ├─ Comm.lua                  -- protocol, send queue (lockdown/throttle), sync
│  ├─ Permissions.lua           -- guild rank checks
│  ├─ Notify.lua                -- chat lines, sounds, group/whisper warnings
│  ├─ Menu.lua                  -- Menu.ModifyMenu hooks
│  ├─ AutoSpit.lua              -- focus/target → emote, cooldowns
│  ├─ Kills.lua                 -- PARTY_KILL + honor-gain parsing, dedup, kill records
│  ├─ Dialogs.lua               -- StaticPopup add/edit/confirm-remove
│  └─ UI/
│     ├─ MainFrame.lua          -- window with tabs: Spitlist | Scoreboard
│     ├─ ListTab.lua            -- list (ScrollBox), search, add/remove
│     ├─ ScoreboardTab.lua      -- ranking table
│     ├─ Tooltip.lua            -- tooltip line
│     └─ TargetIcon.lua         -- portrait indicator
├─ tests/                       -- busted specs for Data/Merge/Util with WoW API stubs
├─ .pkgmeta                     -- packager config (Ace3 externals)
├─ .luarc.json                  -- Lua LS config with WoW API annotations
├─ .github/workflows/ci.yml      -- luacheck + busted on every push
└─ .github/workflows/release.yml -- on tag v*: BigWigs packager → zip attached to a GitHub Release
```

Example TOC:
```
## Interface: 16001
## Title: Spitlist
## Notes: Guild-shared list of players to avoid.
## Author: <you>
## Version: @project-version@
## SavedVariables: SpitlistDB
## AddonCompartmentFunc: Spitlist_OnCompartmentClick
## IconTexture: Interface\Icons\Spell_Nature_Acid_01

embeds.xml
Locales\enUS.lua
Util.lua
Data.lua
...
```

## 7. Best practices we'll follow

- **One global** (`Spitlist`). Everything else is local or on the addon table, so we don't leak globals.
- **No taint:** never overwrite Blizzard functions. Use `Menu.ModifyMenu`, `hooksecurefunc`, `HookScript`, and `TooltipDataProcessor` only. Our own frames are insecure and fine in combat. Anything that anchors to or modifies Blizzard's secure unit frames waits until `InCombatLockdown()` is false.
- **Secret-safe:** run `issecretvalue()` before comparing or looking up unit-derived values (section 2.2).
- **Respect throttles:** all comms go through AceComm/ChatThrottleLib plus our lockdown-aware queue. Stagger replies with jitter.
- **Events over OnUpdate:** react to `PLAYER_TARGET_CHANGED` / `GROUP_ROSTER_UPDATE`, never poll.
- **Pure core logic** (Data/Merge/Util) without WoW API calls, so we can unit-test it outside the game with `busted`.
- **Localization-ready** strings from day one (enUS only to start).
- **Capability probes** for APIs we're unsure of on Forever, so a missing API degrades a feature instead of throwing.
- Keep it **guild-internal**: never post the list to public channels. Reasons stay factual. That keeps the addon well clear of harassment concerns under Blizzard's ToS.

## 8. Dev environment & tooling

- **Editor:** VS Code + *Lua* (sumneko LuaLS) + *WoW API* extension (Ketho), for API autocompletion and annotations.
- **In game:** BugGrabber + BugSack (error capture), `/reload`, `/dump`, `/fstack` (frame inspector), `/etrace` (event trace), `Menu.PrintOpenMenuTags()`. DevTool for table inspection, if it has a Forever build.
- **Dev loop:** symlink `forever-spitlist/Spitlist` into the Forever AddOns folder → edit → `/reload`.
- **Tests:** `busted` for the pure modules, run locally and in CI.
- **Lint:** `luacheck` with a WoW globals std.
- **Source control:** GitHub repo. `Libs/` is not committed; the packager fetches Ace3 via `.pkgmeta` (a small script fetches them locally for dev).
- **Release (decided: guild-only for now):** push a `v1.2.3` tag → GitHub Action runs the BigWigs packager (fetches libs, replaces `@project-version@`) → `Spitlist-v1.2.3.zip` attached to a GitHub Release. Guild members download it and unzip into their AddOns folder. No CurseForge/Wago. The packager can publish there later by adding API keys.
- **Version check:** the `HELLO` message carries the addon version, so members on an old version get a "new version available" chat line with the releases link.

## 9. Milestones

1. **Skeleton:** TOC, libs, Core, SavedVariables, `/spit` prints. Verify interface number, folder and TOC suffix in game.
2. **Data + slash commands:** add/remove/check via slash, normalization, unit tests for Merge.
3. **Right-click + dialog:** `Menu.ModifyMenu` hooks on the verified tags + StaticPopup reason prompt.
4. **Comms:** live `ADD`/`DEL` broadcast + notifications. Test with two accounts in the guild.
5. **Sync:** `HELLO`/`REQ`/`DATA` with jitter, lockdown queue, permission checks.
6. **UI marking + auto-spit:** list window, tooltip line, target icon, group-join warning, auto-spit on focus.
7. **Kill scoreboard:** kill detection spike first (test both signals against a real player kill on Forever), then kill log + sync + Scoreboard tab + kill notifications.
8. **Polish:** settings panel (`Settings.RegisterCanvasLayoutCategory`), compartment button, localization, packaging/CI.

## 10. Decisions (2026-12-21)

1. **Right-click target:** unit frames (target, focus, party, raid). Chat/roster menus later, if wanted.
2. **Removal rights:** original adder + officers (configurable rank threshold).
3. **Adding:** every guild member can add.
4. **Expiry:** none. Entries and tombstones are kept forever.
5. **Marking v1:** list window, tooltip line, target-portrait icon, group-join warning. No chat-name or nameplate markers in v1.
6. **Name:** "Spitlist" (folder `Spitlist`, global `Spitlist`, comm prefix `SPITLIST`).
7. **Distribution:** guild-only zip via GitHub Releases. Source on GitHub.
8. **Auto-spit (2026-12-22):** spit emote when focusing a spitlisted player. Default on, 5-minute cooldown per player, optional also-on-target.
9. **Kill scoreboard (2026-12-22):** kills and killing blows per guild member, self-reported by each addon user, all-time.

## 11. Things to verify in the Forever client before/during milestone 1

- [ ] `/dump select(4, GetBuildInfo())` → interface number
- [ ] AddOns folder path and whether `_Forever.toc` is picked up
- [ ] `Menu.PrintOpenMenuTags()` on target, party, raid, chat-name and guild-roster menus
- [ ] `TooltipDataProcessor` exists
- [ ] `C_EncodingUtil` exists
- [ ] `SendAddonMessage` on GUILD inside a dungeon: does it return `AddOnMessageLockdown`?
- [ ] `C_ChatInfo.PerformEmote` exists? Does `DoEmote("SPIT", "<focus name>")` spit on the focus when it isn't your target?
- [ ] Kill a player in world PvP: does `PARTY_KILL` fire with a usable `targetGUID`? Does `CHAT_MSG_COMBAT_HONOR_GAIN` fire and name the victim? Are either secret?

## Sources

- [WoW Forever addon development guide (wowforeverguides.com)](https://wowforeverguides.com/addons/developers)
- [Do Classic Era addons work in WoW Forever? (bindonforever.com)](https://bindonforever.com/articles/do-classic-era-addons-work-in-wow-forever)
- [WoW Forever addons: rules & install (gamgem.com)](https://gamgem.com/wow-forever/addons)
- [API C_ChatInfo.SendAddonMessage (warcraft.wiki.gg)](https://warcraft.wiki.gg/wiki/API_C_ChatInfo.SendAddonMessage)
- [Blizzard Menu implementation guide (warcraft.wiki.gg)](https://warcraft.wiki.gg/wiki/Blizzard_Menu_implementation_guide)
- [Secret Values (warcraft.wiki.gg)](https://warcraft.wiki.gg/wiki/Secret_Values)
- [Patch 12.0.0 API changes (warcraft.wiki.gg)](https://warcraft.wiki.gg/wiki/Patch_12.0.0/API_changes)
- [AceComm-3.0 API (wowace.com)](https://wowace.com/projects/ace3/pages/api/ace-comm-3-0)
- [API DoEmote (warcraft.wiki.gg)](https://warcraft.wiki.gg/wiki/API_DoEmote)
- [API SendChatMessage (warcraft.wiki.gg)](https://warcraft.wiki.gg/wiki/API_SendChatMessage)
- [MobInfo2: PARTY_KILL / UNIT_DIED instead of the combat log (CurseForge)](https://www.curseforge.com/wow/addons/mobinfo2?page=11)
- [TravelLog PR: honorable kills on Forever (GitHub)](https://github.com/rasmustilljander/wow-addon/pull/34)
- [Warlords Forever: named kill tracking via honor-gain chat (CurseForge)](https://www.curseforge.com/wow/addons/warlords-forever)
