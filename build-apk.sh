#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
output="${1:-"$PWD/DeskLaunch.apk"}"
sdk="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-$HOME/Library/Android/sdk}}"
export JAVA_HOME="${JAVA_HOME:-/Applications/Android Studio.app/Contents/jbr/Contents/Home}"
export PATH="$JAVA_HOME/bin:$PATH"
tools="$sdk/build-tools/36.0.0"
platform="$sdk/platforms/android-36/android.jar"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
mkdir -p "$scratch/classes" "$scratch/dex"
"$tools/aapt2" compile --dir android/res -o "$scratch/resources.zip"
"$tools/aapt2" link -I "$platform" --manifest android/AndroidManifest.xml     --java "$scratch" -o "$scratch/base.apk" "$scratch/resources.zip"
javac --release 17 -classpath "$platform" -d "$scratch/classes" android/src/*.java "$scratch/dev/desklaunch/android/R.java"
(cd "$scratch/classes" && jar cf "$scratch/classes.jar" .)
"$tools/d8" --min-api 35 --lib "$platform" --output "$scratch/dex" "$scratch/classes.jar"
(cd "$scratch/dex" && zip -q "$scratch/base.apk" classes.dex)
"$tools/zipalign" -f 4 "$scratch/base.apk" "$scratch/aligned.apk"
key="${DESKLAUNCH_KEYSTORE:-$PWD/.signing.p12}"
if [[ ! -e "$key" ]]; then
    keytool -genkeypair -keystore "$key" -storepass android -keypass android -alias glassrelay         -dname "CN=DeskLaunch Local Build" -keyalg RSA -keysize 2048 -validity 10000
fi
"$tools/apksigner" sign --ks "$key" --ks-key-alias glassrelay --ks-pass pass:android     --out "$output" "$scratch/aligned.apk"
rm -f "$output.idsig"
