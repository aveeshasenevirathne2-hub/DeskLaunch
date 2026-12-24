#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="${1:?Provide the absolute path to DeskLaunch.app}"
output="${2:?Provide the absolute path to the output DMG}"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
swift installer/DrawBackground.swift "$scratch/background.png"
uvx dmgbuild -s installer/settings.py -Dapp="$app" -Dbackground="$scratch/background.png"     DeskLaunch "$scratch/DeskLaunch.dmg"
hdiutil verify "$scratch/DeskLaunch.dmg"
mv "$scratch/DeskLaunch.dmg" "$output"
