#!/usr/bin/env bash
# Symlinks this repo into the game's AddOns folder as "Spitlist", so /reload picks up edits.
# Usage: scripts/link-addon.sh "/Applications/World of Warcraft/_forever_/Interface/AddOns"
set -euo pipefail
addons="${1:?Usage: $0 <path to Interface/AddOns>}"
repo="$(cd "$(dirname "$0")/.." && pwd)"
[ -d "$addons" ] || { echo "Not a directory: $addons" >&2; exit 1; }
[ -d "$repo/Libs/AceComm-3.0" ] || { echo "Run scripts/fetch-libs.sh first." >&2; exit 1; }
if [ -e "$addons/Spitlist" ] && [ ! -L "$addons/Spitlist" ]; then
    echo "$addons/Spitlist exists and is not a symlink; move it away first." >&2; exit 1
fi
ln -sfn "$repo" "$addons/Spitlist"
echo "Linked $addons/Spitlist -> $repo"
