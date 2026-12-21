#!/usr/bin/env bash
# Fetches the embedded libraries into Libs/ for local development.
# Releases don't need this: the BigWigs packager reads .pkgmeta instead.
set -euo pipefail
cd "$(dirname "$0")/.."

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

git clone --quiet --depth 1 https://github.com/WoWUIDev/Ace3.git "$tmp/Ace3"
mkdir -p Libs
for lib in LibStub CallbackHandler-1.0 AceSerializer-3.0 AceComm-3.0; do
    rm -rf "Libs/$lib"
    cp -R "$tmp/Ace3/$lib" "Libs/$lib"
done
echo "Libraries installed in Libs/ (Ace3 $(git -C "$tmp/Ace3" log -1 --format=%h))"
