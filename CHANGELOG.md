# Changelog

All notable changes to this addon are documented here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Fixed
- "Your realm isn't known yet": the realm is now detected via GetNormalizedRealmName, UnitFullName, GetRealmName and guild info; if the client reports none (Forever may not expose realm names), everyone falls back to the same realm name, "Forever", so keys still match.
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
