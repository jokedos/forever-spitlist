# Developing Spitlist

## Setup

Requirements: git, bash, and Lua 5.1 or LuaJIT for the tests (`brew install luajit`).

The repo is a complete addon: the libraries are committed in `Libs/`.

**Simplest (any OS):** clone the repo straight into the AddOns folder as `Spitlist`:

```bash
cd "<WoW>/_forever_/Interface/AddOns"
git clone <this repo> Spitlist
# later: git pull, then /reload in game
```

**Keep the repo elsewhere and link it into the game:**

```bash
# macOS / Linux
scripts/link-addon.sh "/Applications/World of Warcraft/_forever_/Interface/AddOns"
```
```cmd
:: Windows (junction, no admin rights needed)
mklink /J "C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\Spitlist" "%USERPROFILE%\forever-spitlist"
```

Edit the files, then `/reload` in game.

**Updating the libraries:** run `scripts/fetch-libs.sh` (it needs Git Bash on Windows), test in game, then commit `Libs/`.

**Recommended editor:** VS Code with the *Lua* extension (LuaLS) and Ketho's *WoW API* extension. `.luarc.json` is already set up. `.editorconfig` sets the formatting: 4 spaces, LF line endings.

**Recommended in-game tools:**
- **BugGrabber + BugSack:** collect Lua errors.
- `/dump <expr>`: inspect a value, e.g. `/dump Spitlist.Data.store`.
- `/fstack`: inspect frames. `/etrace`: watch events.
- `/run Menu.PrintOpenMenuTags()` while a menu is open: prints its tag.

## Tests and lint

The pure modules (`Util.lua`, `Data.lua`, and the parsing in `Kills.lua`) are unit-tested outside the game. `tests/sync_spec.lua` is an integration test: two simulated clients run the real `Comm.lua` and AceSerializer through a fake transport that, like the Forever server, only delivers whispers addressed to the bare "First Last".

```bash
luajit tests/run.lua      # bundled busted-compatible runner, no dependencies
busted                    # the same specs with real busted (CI uses this)
luacheck .                # lint (CI uses this)
```

Tests load the addon files exactly as the client does: each file gets `("Spitlist", ns)` as its varargs. Keep WoW API calls out of `Util.lua` and `Data.lua`, so they stay testable. Pass in time, actor and permission checks as arguments instead.

**CI** (`.github/workflows/ci.yml`) runs luacheck and busted on every push and pull request.

## Conventions

- **Globals:** one namespace global, `Spitlist`. Everything else is `local` or lives on `ns`. If you need a new global, add it to `.luacheckrc` and say why.
- **Secret values:** every value from `UnitName`, `UnitClass`, `UnitIsPlayer`, GUIDs, chat events and so on goes through `ns.SafeString` / `ns.SafeBool` before you compare, index or branch on it.
- **Taint:** no overwriting Blizzard functions. Use `hooksecurefunc`, `HookScript`, `Menu.ModifyMenu` and `TooltipDataProcessor` instead. Don't touch protected frames.
- **Data from peers:** never trust it. Validate and sanitize in `Data.Validate*`. Anything printed to chat must go through `Util.SanitizeText`.
- **Strings:** user-facing strings go through `L["English text"]`. To add a language, create `Locales/deDE.lua` with `if GetLocale() ~= "deDE" then return end` and assign `ns.L["English text"] = "…"`. List the file in the TOC after `Init.lua`.
- **Events:** register with `ns:RegisterEvent`. It ignores events the client doesn't have, so a missing API disables a feature instead of throwing an error.
- **Wire format:** if you change it incompatibly, bump `ns.PROTOCOL`, and update `ns.MIN_PROTOCOL` if old clients can no longer be understood.
- **Saved data:** if you change the schema, bump `DB_VERSION` in `Core.lua` and add a step to `migrate()`.

## Releasing

Releases are guild-only zips attached to GitHub Releases.

1. Update `CHANGELOG.md`.
2. Commit, then tag: `git tag v1.0.0 && git push origin v1.0.0`.
3. The **Release** workflow runs the BigWigs packager, which:
   - replaces `@project-version@` in the TOC,
   - leaves out `docs/`, `tests/`, `scripts/` and the dotfiles,
   - attaches `Spitlist-v1.0.0.zip` to the release.
4. Post the release link in the guild Discord.

Set `ns.RELEASES_URL` in `Init.lua` to the repo's releases page, so "newer version available" notices include the link.

To publish to CurseForge or Wago later, add their project IDs to the TOC (`## X-Curse-Project-ID`, `## X-Wago-ID`) and their API keys as repository secrets (`CF_API_KEY`, `WAGO_API_TOKEN`). The packager picks them up automatically.

> If the packager rejects the unfamiliar Forever interface number (16001), add `args: -g <version>` to the packager step. Check the packager's README for the Forever game type.

## Troubleshooting sync

1. Everyone runs the same version: Esc → Options → AddOns → Spitlist shows it.
2. `/spl ping`: each guild mate running Spitlist answers with their version. No answers means messages aren't getting through. Have the other person turn on `/spl debug` and watch for a `got PING` line.
3. Both run `/spl debug`, then one runs `/spl sync`. The log shows each step:
   - `HELLO from …: data differs`, then `syncing with …: sending N entries`.
   - `sent … result Success`; any other result is the game's reason for refusing.
   - `… record(s) rejected (denied / invalid)`: the other side's data broke a rule.
   - `dropped message …: <reason>`: why a message was ignored.
4. `comms: trial/veteran account=true`: that account can't send addon messages on Forever.

## In-game verification checklist

These facts come from third-party sources and must be confirmed on the live Forever client. Each one has a fallback in the code.

- [ ] `/dump select(4, GetBuildInfo())` matches `## Interface:` in `Spitlist.toc` (currently 16001). If not, update the TOC.
- [ ] The AddOns folder is `_forever_/Interface/AddOns` and the addon shows up in the AddOns list.
- [ ] Right-click menus show **Add to Spitlist…** on target, focus, party and raid frames. If one doesn't, open it, run `/run Menu.PrintOpenMenuTags()`, and add the printed tag to `MenuHooks.TAGS` in `Menu.lua`.
- [ ] Tooltip line appears. Fallback: the `OnTooltipSetUnit` hook.
- [ ] **Names:** `/spl debug` shows `UnitName(player)=<first>, <surname>`. Target someone with a surname: the frog button tooltip shows "First Surname".
- [ ] **Raw senders:** with `/spl debug` on, `/spl sync` logs `addon message ... from raw sender "..."`. Note whether the sender includes the surname and/or a `-Realm` suffix, and what roster names look like (`roster name #1`). If senders omit surnames, see the limitation in ARCHITECTURE.md → Player identity.
- [ ] **Other layer:** a guild mate on a different layer adds someone by typing "First Surname". When you meet that player, the marker shows.
- [ ] Two accounts in the guild: adding on one shows the notification on the other. `/reload` the second account while the first adds someone, then `/spitlist sync` to test catch-up.
- [ ] In a dungeon: add someone. The message should go out after you leave, or when lockdown ends.
- [ ] Focus a listed player: your character spits on them, even if they aren't your target. If the emote goes to your target instead, turn on "also on target" and document it.
- [ ] Kill a listed player in world PvP: check that a kill is recorded. If not, check which events fire with `/etrace`: `PARTY_KILL`, `CHAT_MSG_COMBAT_HONOR_GAIN`.
