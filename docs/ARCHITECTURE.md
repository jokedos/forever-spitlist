# Spitlist architecture

## Target client

WoW: Forever (launched 4 Nov 2026) runs on the **modern "Mainline" UI** and shares most of the 12.x (Midnight) addon API. Classic Era code and tutorials don't apply. Two Midnight rules shape this addon:

- **Secret values.** In restricted contexts (combat, encounters, PvP, instanced maps) some APIs return secrets. Comparing, indexing or boolean-testing a secret throws. Every value from a unit API goes through `ns.SafeString` / `ns.SafeBool` (`Init.lua`), which turn secrets into `nil`.
- **Addon message lockdown.** `C_ChatInfo.SendAddonMessage` can return `AddOnMessageLockdown`. `Comm.lua` re-queues such messages.

The combat log is unavailable, so kill detection uses `PARTY_KILL` and the honor-gain chat event (see below).

## Files and load order

Load order is defined in `Spitlist.toc`. Each file receives the private namespace `ns`. The only global the addon creates for its own use is `Spitlist` (= `ns`, for `/dump` and other addons); the rest are names WoW requires (saved variables, slash command, compartment functions).

| File | Responsibility | WoW API? |
|---|---|---|
| `embeds.xml` | Loads LibStub, CallbackHandler, AceSerializer, AceComm (+ ChatThrottleLib) | — |
| `Init.lua` | Namespace, constants, defaults, secret-value helpers, event dispatcher, internal callbacks, `Print` | yes |
| `Util.lua` | Name normalization, text sanitizing, UTF-8, hashing, versions | **no** (unit-tested) |
| `Data.lua` | Data model, validation, last-writer-wins merge, kill log, scoreboard, sync buckets | **no** (unit-tested) |
| `Permissions.lua` | Guild roster cache, edit/remove rule | yes |
| `Comm.lua` | Encoding, lockdown-aware outbox, sync protocol, message handlers | yes |
| `Notify.lua` | Chat lines, sounds, group/whisper/invite warnings | yes |
| `Actions.lua` | User actions: add, edit, remove, record/claim kill | yes |
| `Dialogs.lua` | StaticPopup dialogs | yes |
| `Menu.lua` | Right-click entries via `Menu.ModifyMenu` | yes |
| `AutoSpit.lua` | `/spit` on focus (and optionally target) | yes |
| `Kills.lua` | Kill detection; honor-message parsing is pure and unit-tested | partly |
| `UI/Theme.lua` | Community Frog palette, icons, chat prefix, themed widget helpers (loaded right after `Init.lua`) | yes |
| `UI/Templates.xml` | Row template for tables | — |
| `UI/MainFrame.lua` | Window, tabs, ScrollBox table widget | yes |
| `UI/ListTab.lua`, `UI/ScoreboardTab.lua` | The two tabs | yes |
| `UI/Tooltip.lua` | Tooltip line (`TooltipDataProcessor`, with `OnTooltipSetUnit` fallback) | yes |
| `UI/UnitIcons.lua` | Spit marker / quick-add frog button on target/focus portraits | yes |
| `UI/Nameplates.lua` | Pulsing spit marker above spitlisted players' nameplates (own child frames; skips forbidden plates and secret names) | yes |
| `UI/Settings.lua` | Options panel (`Settings.RegisterCanvasLayoutCategory`) | yes |
| `Core.lua` | Saved variables, guild scoping, slash commands, compartment button, startup | yes |

Modules talk through **internal callbacks** (`ns:On` / `ns:Fire`): `STORE_READY`, `ENTRIES_CHANGED`, `KILLS_CHANGED`, `ROSTER_READY`, `SETTINGS_CHANGED`. The UI only rebuilds the visible tab and marks the others dirty.

## Data model

```lua
SpitlistDB = {                          -- account-wide (SavedVariables)
  version = 2,                          -- 2 = first name + surname identity (v1 data was dropped)
  settings = { ... },                   -- see ns.DEFAULTS in Init.lua
  guilds = {
    ["Community Frog"] = {              -- one list per guild name ("__noguild" when guildless)
      entries = {
        ["elroy jenkins"] = {           -- key: Util.CharacterKey(first, surname), lower-case
          key, first, surname?, class?, -- surname optional; class = class file name, e.g. "ROGUE"
          reason,                       -- sanitized, max 140 characters
          addedBy, addedAt,             -- "First Surname", GetServerTime()
          updatedBy, updatedAt,         -- last writer
          deleted,                      -- tombstone; never purged
        },
      },
      kills = {
        ["alice ashwood:1766300123:elroy jenkins"] = {   -- id = killerKey:at:victimKey
          id, killer, victim, victimName, at, kb, claimed, zone?,
        },
      },
    },
  },
}
SpitlistCharDB = { spitCooldowns = { [key] = time } }   -- per character
```

## Player identity

WoW: Forever has no player-facing realms. Characters are named **first name + optional surname** and are unique per region. Hidden backend realms exist, so names from the client may carry a `-BackendRealm` suffix.

- **One parser:** `Util.ParseCharacter(text)` reads every name the addon sees: typed, pasted, sender names, roster, kill messages. It cleans pasted junk, drops a `-Suffix`, splits on the space, and validates both parts. Letters only, in any script.
- **Units:** `ns:UnitIdentity(unit)` turns `UnitName(unit)` into first + surname. On Forever the second return value is the **surname**, not the realm; a second value that isn't a valid name part (a backend realm with digits, say) is ignored.
- **List matching is exact:** `Data:IsListed(first, surname)` looks up `CharacterKey(first, surname)`. A surname-less entry only matches surname-less characters.
- **Message senders are compared leniently:** `Util.SameCharacter` treats "Elroy" and "Elroy Jenkins" as the same sender, because addon-message and whisper senders may omit the surname. It's used only for impersonation and self checks, never for list matching. Known limitation: if senders do omit surnames, two guild members with the same first name are indistinguishable as senders. `/spitlist debug` logs the raw sender names so this can be verified.

**Merging entries: last writer wins.** The record with the higher `updatedAt` wins. Ties are broken by `updatedBy`, then by the full record signature. This order is deterministic, so every client ends up with the same record whatever order the updates arrive in (`Data.IsNewer`; tested in `tests/data_spec.lua`).

- **Removals** leave a tombstone (`deleted = true`) so they sync too. Tombstones are kept forever: if they were purged, a member who was offline for months would sync the entry back.
- **Re-adding** a removed player gets a timestamp newer than the tombstone, even if clocks disagree.
- **Kills** are an append-only set keyed by `id`. Merging is a union. The only update is upgrading `kb` to `true` when the killing blow is learned later. The scoreboard is computed from the log, never stored.

**Independent adds vs. edits.** Two records are the same *lineage* if they share `addedBy` and `addedAt`. Within a lineage, a newer version is an edit and needs permission (see below). A record from a *different* lineage is an independent add of the same player, e.g. two members listed them separately. It's settled by last-writer-wins without a permission check. Otherwise each side would reject the other's record forever and the lists would never converge (fixed in 1.0.1). Removals always need permission, whatever the lineage.

**Validation.** Everything from the network passes `Data.ValidateEntry` / `Data.ValidateKill`:
- Names (first name, surname, actors) and types are checked, and the key/id must match the content.
- Timestamps may be at most 5 minutes in the future, so nobody can make an entry "undeletable".
- Reasons are re-sanitized: `|` escape codes and control characters are removed, and the length is capped.

## Permissions

`Permissions.CanModify(actor, existing)`:
- **Anyone** may add.
- **Updates and removals** are allowed for the original adder and for guild rank index `0..ns.OFFICER_MAX_RANK` (default 1).
- **Actors not in the roster** (left the guild, roster not loaded yet) are accepted. We can't verify them, and rejecting would stop the guild's copies from converging.

The rule is a constant, not a setting: every client must accept exactly the same changes.

Live messages must come from the player they claim to be from:
- `ENTRY.updatedBy` must equal the sender.
- `KILL.killer` must equal the sender.
- Whispers are only accepted from current guild members.

## Sync protocol

Prefix `SPITLIST`, transported by AceComm-3.0. AceComm splits messages longer than 255 bytes into chunks, and ChatThrottleLib keeps traffic under the server throttle.

**Payload encoding:** `AceSerializer` output, prefixed with a format byte:
- `S` = plain.
- `Z` = Deflate-compressed with `C_EncodingUtil.CompressString`, then `EncodeBase64`. Used only for messages of 1000+ bytes (large catch-up syncs), only when the result is smaller, and only if a compress → decompress self-test passes when the addon loads. Receivers always accept both formats.

Every message carries `t` (type) and `p` (protocol version, `ns.PROTOCOL`).

| Type | Channel | Fields | Meaning |
|---|---|---|---|
| `HELLO` | GUILD | `v`, `h` | "I'm here, here are my digests." Sent 10 s after login (once the roster is known) and on `/spitlist sync`; at most every 30 s. |
| `HI` | WHISPER (to the bare "First Last") | `v`, `h` | "My data differs from yours." Sent after a random 1–6 s delay. |
| `SYNCING` | GUILD | `peer` | "I'm syncing with `peer`." Everyone else cancels their pending `HI`, so only one guild mate answers. |
| `SYNC` | WHISPER | `eb`, `kb`, `e`, `k`, `reply` | The records in the differing buckets. With `reply = true` the receiver answers with its own records for the same buckets. |
| `ENTRY` | GUILD | `e` | Live add, update or removal |
| `KILL` | GUILD | `k` | Live kill |
| `PING` | GUILD | `v` | `/spitlist ping` |
| `PONG` | WHISPER | `v`, `seen`, `raw` | Answer to `PING`: version, and how the pinger's name arrived (parsed and raw) |

**Whisper targets on Forever.** Incoming sender names can carry a backend-realm suffix ("First Last-ClassicBetaPvP2"). The Forever server **refuses** whispers to such a name ("No player named … is currently playing"). Replies are therefore always whispered to the parsed "First Last" (`Comm:Whisper`).

**Digests.** Entries and kills are each spread over 16 buckets by `Hash(id) % 16`. A bucket's digest is the sum of its records' hashes modulo 2³¹−1. The sum doesn't depend on record order, and the digest has a fixed size however big the list grows.

**A login, step by step:**

```
A (just logged in)                 guild                         B (online)
HELLO {h} ─────────────────────────▶ every member compares digests
                                                   differs → waits 1–6 s
                     ◀──────────────────────────── HI {h}  (WHISPER)
SYNCING {peer=B} ──────────────────▶ others cancel their pending HI
SYNC {eb,kb,e,k,reply=true} ───────────────────────▶ merges A's records
                     ◀──────────────────────────── SYNC {eb,kb,e,k,reply=false}
merges B's records
```

After the exchange, A and B hold the same data in those buckets. Other members catch up the same way the next time they log in, so the guild converges over time.

**Versions.**
- A message with a higher protocol number is ignored, and the user is told once to update.
- `v` (the addon version) prints a one-time "newer version available" notice. Set `ns.RELEASES_URL` to include a download link.

**Lockdown handling** (`Comm.lua`):
- Before sending, the addon checks `C_ChatInfo.InChatMessagingLockdown()` if the client has it.
- If a chunk's send result is `AddOnMessageLockdown`, the whole message goes back into the outbox.
- The outbox is retried every 15 s and on `PLAYER_REGEN_ENABLED`, `PLAYER_ENTERING_WORLD` and `ZONE_CHANGED_NEW_AREA`, up to 8 attempts per message.

## Kill detection

Two signals, merged per victim within 3 s, with duplicates ignored for 10 s:

1. **`PARTY_KILL(attackerGUID, targetGUID)`**: counted when the attacker is the player or their pet and the target GUID is a player. The victim's name comes from `GetPlayerInfoByGUID`. This counts as a killing blow.
2. **`CHAT_MSG_COMBAT_HONOR_GAIN(text)`**: the victim's name is parsed with patterns built from the client's localized `COMBATLOG_HONORGAIN` / `COMBATLOG_HONORGAIN_NO_RANK` strings. This counts as a kill.

A kill only counts if the victim is on the list at that moment. Manual **claims** create a kill with `claimed = true`, limited to one claim per victim every 5 minutes.

## UI and taint

- **Menus:** `Menu.ModifyMenu` appends to Blizzard's menus without replacing their handlers.
- **Tooltips:** hooked with `TooltipDataProcessor.AddTooltipPostCall`.
- **Portrait icons:** our own child frames. We never move or modify Blizzard's secure unit frames.
- **Dialogs:** StaticPopup with `preferredIndex = 3`, which avoids the shared popup slots known to cause taint.
- **Window:** an ordinary insecure frame, closable with Escape (`UISpecialFrames`).
