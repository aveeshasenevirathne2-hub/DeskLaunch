#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
destination="${1:-"$PWD/DeskLaunch.app"}"
mkdir -p "$destination/Contents/MacOS" "$destination/Contents/Resources"
cp mac/Info.plist "$destination/Contents/"
cp mac/Resources/DeskLaunch.icns "$destination/Contents/Resources/"
rm -f "$destination/Contents/Resources/desklaunch.py"
xcrun swiftc -parse-as-library -O -target "$(uname -m)-apple-macosx26.0" mac/DeskLaunchListener.swift -o "$destination/Contents/MacOS/DeskLaunchListener"
if [[ -n "${DESKLAUNCH_ENGINE_DIR:-}" ]]; then
    mkdir -p "$destination/Contents/Resources/Engine"
    cp "$DESKLAUNCH_ENGINE_DIR"/{scrcpy,scrcpy-server,scrcpy.png,disconnected.png,LICENSE} "$destination/Contents/Resources/Engine/"
fi
xcrun swiftc -parse-as-library -O -target "$(uname -m)-apple-macosx26.0" mac/DeskLaunch.swift mac/Phone.swift -o "$destination/Contents/MacOS/DeskLaunch"
codesign --force --sign - "$destination"
