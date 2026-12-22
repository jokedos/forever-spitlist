# Changelog

All notable changes to this addon are documented here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [1.0.1] - 2026-12-22

Sync fixes. Compatible with 1.0.0, but update everyone: the fixes only help when both sides have them.

### Fixed
- **Lists never converged when two members added the same player independently.** The later add was rejected as an unauthorized edit on every sync, forever. Independent adds are now settled by last-writer-wins. Editing someone else's reason and removing someone else's entry still require being the adder or an officer.
- **Catch-up sync failed with guild mates on another backend realm.** Replies were whispered to the sender name as received ("First Last-Realm"), which the Forever server refuses. Whispers now always go to the bare "First Last".
- The whisper guild-membership check accepts a unique first name when the roster and sender formats differ (never across two different surnames), and accepts whispers while the roster is still loading.
- Typed names follow Forever's capitalization rule (first letter capital, rest lowercase, accents included), so "ÄTSCH" finds "Ätsch".

### Changed
- Plainer wording: the jokey frog phrases are gone (taglines, "Splat!", "Toad alert!", "Frog of the Day", "the pond"). The look is unchanged. The daily message is now "Today's top spitter", and the scoreboard tab is "Scoreboard".
- Compression is only used for large catch-up syncs (1000+ bytes), and only if a compress/decompress round trip works at startup. Everyday messages are plain text.

### Added
- `/spitlist ping`: every online guild mate running Spitlist 1.0.1+ answers with their version and how your name reached them. An end-to-end test of guild messaging.
- `/spitlist debug` now logs every sent message with the game's result code, and the reason for every ignored message or rejected record. It also shows whether this is a trial account, whether compression is active, and how many messages are queued.
- Warning at login for Trial/Veteran accounts, which can't send addon messages on Forever.
- `tests/sync_spec.lua`: integration test running two clients through the real comm code.

## [1.0.0] - 2026-12-22

Developed as 0.5.0, released as 1.0.0.

**Breaking:** players are identified by their Forever name, not `Name-Realm`. Your old list is cleared on first login, and v0.5 doesn't talk to older versions (protocol 2). Everyone in the guild needs to update.

### Changed
- Players are identified by **first name + optional surname** ("Elroy Jenkins"). Realms are no longer part of identity: Forever has no player realms, and `UnitName` returns the surname where retail returns the realm. This fixes adding players who aren't on your layer: typing their name now produces the same entry as targeting them.
- Matching is exact: an entry without a surname only matches characters without one. The add popup warns when no surname is given.
- `/spitlist add Elroy Jenkins: reason` (colon before the reason). Without a colon, the whole text is the name and the reason popup opens.
- One name parser for every source (typed, pasted, unit, chat/addon sender, guild roster, kill messages). A `-BackendRealm` suffix is ignored.
- Sync replies go to the exact sender name the client reported, so they reach guild mates on any backend realm. Sender checks accept a sender name without a surname.
- The guild list is stored per guild name only.

### Removed
- Realm detection and the "Forever" fallback realm from 0.4.0.

### Added
- `/spitlist plates`: lists every visible nameplate with what the addon reads from it (name, on the list or not, marker shown, or why not: forbidden plate, hidden name, setting off).
- `/spitlist debug` also logs raw addon-message sender names and the first guild roster names, to verify the name formats Forever uses.

### Fixed (from 0.4.0)
- "Your realm isn't known yet" error: replaced by the realm-free identity above.
- Pasted names ("Copy Character Name") were rejected: names are now cleaned of color/link codes, brackets, quotes, invisible characters and spaces around the hyphen. Your own realm is looked up again if it wasn't known at login. The error now says which part was wrong.
- "+ Add player" always said the name was invalid: popup text is now captured while typing, because newer clients can clear the box before OnAccept reads it.
- Names with letters like ä, ö, å were rejected or mangled on some clients: name checks, trimming, sanitizing and case conversion now use explicit byte ranges instead of locale-dependent Lua character classes.
- Right-click entry was hidden when the client returned a secret value for "is this a player"; now only a known non-player hides it.

### Added
- Nameplate marker: a pulsing spit icon with a "SPIT" tag above spitlisted players' nameplates (open world; friendly plates need Shift+V; not possible on forbidden friendly plates in instances). Toggle in settings.
- Quick-add frog button on the target and focus portraits: target an unlisted player, click the frog, type the reason. Listed players show the spit marker instead (click opens the list). Toggle in settings.
- Community Frog theme: swamp-green window with the frog mascot, flat themed tabs and buttons, rotating taglines, frog-flavored chat lines, frog crown for the top spitter.
- "Frog of the Day" message ~25 s after login: who squashed the most spittables in the last 24 hours (toggle in settings, or `/spitlist today`).
- `/spitlist debug`: prints client/API info and logs every unit menu the addon sees, with the reason it was skipped.

## [0.1.0] - 2026-12-22

First test release. Not yet verified on the live Forever client; see docs/DEVELOPMENT.md for the checklist.

### Added
- Guild-shared spitlist with reasons, synced between guild members who run the addon.
- "Add to Spitlist…" on the right-click menus of target, focus, party and raid frames.
- Chat notifications when guild mates add, update or remove entries; summary after login sync.
- Markers: tooltip line, target/focus portrait icon, warnings on group join, whisper and invite.
- Auto-spit on focus (optional on target), with a per-player cooldown.
- Spittable kill scoreboard: kills and killing blows per member, manual claims.
- List window with search, scoreboard tab, settings panel, addon compartment button.
- Slash commands `/spitlist` and `/spl`.
