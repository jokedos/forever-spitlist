# Spitlist

A **WoW: Forever** addon that gives your guild a shared list of players to avoid: the *spitlist*.

- **Right-click a player's portrait → "Add to Spitlist…"** and type a reason.
- The list is **shared with every guild mate who runs the addon** and kept in sync automatically.
- Spitlisted players are **marked**: a pulsing spit icon above their nameplate, a red line on their tooltip, an icon on your target/focus portrait, and a warning when one joins your group, whispers you or invites you.
- **Auto-spit:** set a spitlisted player as your focus and your character does `/spit` on them.
- **Scoreboard:** counts how many spitlisted players each guild member has killed, and shows **today's top spitter** (most kills in the last 24 hours) when you log in.
- Styled in **Community Frog** green.

> Spitlist is a guild-internal tool. It never posts the list to public channels. Keep reasons factual.

## Install

1. Download the latest `Spitlist-vX.Y.Z.zip` from the GitHub **Releases** page of this repository.
2. Unzip it into your Forever AddOns folder, so that you end up with
   `World of Warcraft/_forever_/Interface/AddOns/Spitlist/Spitlist.toc`.
3. Restart the game (or `/reload`), and make sure **Spitlist** is enabled in the AddOns list on the character screen.

To update, delete the old `Spitlist` folder and unzip the new version. Your list is kept: it lives in the `WTF` folder, not in the addon folder.

## Using it

| I want to… | How |
|---|---|
| Add someone | Target them and click the **frog button** on their portrait. Or right-click their portrait (target, focus, party or raid frame) → **Add to Spitlist…**. Or type it anywhere, even if they aren't on your layer: **+ Add player** in the window, or `/spitlist add Elroy Jenkins: reason`. |
| See the list | `/spitlist` (or `/spl`), or click Spitlist in the addon button under the minimap. |
| See why someone is listed | Hover over them (tooltip line), or `/spitlist check Elroy Jenkins`. |
| Change the reason / remove | Right-click their portrait or their row in the list → **Edit reason…** / **Remove from Spitlist**. |
| Claim a kill the addon missed | Right-click → **I killed them (claim)**, or `/spitlist claim Elroy Jenkins`. |
| See the scoreboard | The **Scoreboard** tab, or `/spitlist top`. Today's top spitter: `/spitlist today`. |
| Force a sync | `/spitlist sync` |
| Check who in the guild runs Spitlist | `/spitlist ping` |
| Change settings | **Settings** button in the window, `/spitlist config`, or Esc → Options → AddOns → Spitlist. |

`/spit` is the game's own emote, so the addon's command is `/spitlist` (short: `/spl`).

### Names

Forever characters have a **first name and a surname** ("Elroy Jenkins"), and there are no realms to worry about. Always enter **both names** when typing someone in. An entry with only a first name matches only a character with no surname, and the add popup warns you about that. Capital letters don't matter.

### Who can do what

- **Anyone** in the guild can add players.
- **Editing and removing** an entry is allowed for the person who added it, and for the guild master and rank 1 officers.
- Entries **never expire**.

### Notifications

When a guild mate adds someone you get a chat line like:

```
Spitlist: [Bob] added [Gankmaster] to the Spitlist: "ninja looted the BRD chest"
```

Changes that arrive while you were offline are summarized in one line when you log in. Each kind of message can be turned off in the settings.

### Auto-spit

When you **focus** a spitlisted player, your character automatically does `/spit` on them. The same player won't be spat on again for 5 minutes. The cooldown, the feature itself, and an "also when I target them" option are in the settings.

### Scoreboard

The addon counts a **kill** when you get honorable-kill credit for a spitlisted player, and a **killing blow** when you (or your pet) land it. Each member's addon reports their own kills to the guild. Kills the addon couldn't detect can be claimed by hand; they're marked as *claimed* in the scoreboard tooltip.

## Known limitations

- **Nameplate markers** only appear on nameplates the game shows (friendly ones need **Shift+V**). `/spitlist plates` shows what the addon sees on each visible nameplate. In dungeons and raids Blizzard locks friendly nameplates, so no addon can mark them there.

- **Only members who run the addon** receive the list, add to it and appear on the scoreboard.
- **Trial and Veteran accounts** can't send addon messages on Forever. They receive the list but can't share their own additions.
- **In dungeons, raids, encounters and PvP** the game blocks addon messages and hides some unit information. The addon queues messages and sends them later, and it skips markers and auto-spit when a name is hidden.
- **Kill detection** depends on what the Forever client reports. If kills aren't detected for you, use **claim**.
- The list is **trust-based**: guild members could edit their own saved data. Anyone not in the guild can't send changes.

## For developers

See [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) (setup, testing, releasing) and [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) (modules, data model, sync protocol). The original design is in [docs/PLAN.md](docs/PLAN.md).
