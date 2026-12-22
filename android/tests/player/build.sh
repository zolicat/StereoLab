#!/bin/bash
set -eu
cd "$(dirname "$0")"
export PATH="$JAVA_HOME/bin:$ANDROID_HOME/build-tools/35.0.0:$PATH"
sdk="$ANDROID_HOME/platforms/android-36/android.jar"
d=$(mktemp -d "${TMPDIR:-/tmp}/stereo-player.XXXXXX")
trap 'rm -rf "$d"' EXIT
aapt2 link -o "$d/app.apk" -I "$sdk" --manifest AndroidManifest.xml
javac --release 8 -Xlint:-options -d "$d" -cp "$sdk" Player.java
d8 --release --min-api 26 --lib "$sdk" --output "$d" "$d/studio/reference/player/Player.class"
(cd "$d" && zip -q -0 app.apk classes.dex)
zipalign -f 4 "$d/app.apk" "$d/ready.apk"
openssl rand -hex 18 > "$d/pass"
keytool -genkeypair -keystore "$d/debug.p12" -alias check -keyalg RSA -dname "CN=Player Test" -storepass:file "$d/pass" -validity 30
apksigner sign --ks "$d/debug.p12" --ks-pass "file:$d/pass" --out "${PLAYER_APK:?Set PLAYER_APK path}" "$d/ready.apk"
