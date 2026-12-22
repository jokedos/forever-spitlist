# Changelog

All notable changes to this addon are documented here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Fixed
- "+ Add player" always said the name was invalid: popup text is now captured while typing, because newer clients can clear the box before OnAccept reads it.
- Names with letters like ä, ö, å were rejected or mangled on some clients: name checks, trimming, sanitizing and case conversion now use explicit byte ranges instead of locale-dependent Lua character classes.
- Right-click entry was hidden when the client returned a secret value for "is this a player"; now only a known non-player hides it.

### Added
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
