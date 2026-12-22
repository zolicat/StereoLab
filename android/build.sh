#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
: "${JAVA_HOME:?Use a JDK 21 installation}"
: "${ANDROID_HOME:?Use Android SDK with platform 36 and build-tools 35.0.0}"
export PATH="$JAVA_HOME/bin:$ANDROID_HOME/build-tools/${BUILD_TOOLS:-35.0.0}:$PATH"
sdk="$ANDROID_HOME/platforms/android-36/android.jar"
d=$(mktemp -d "${TMPDIR:-/tmp}/stereo-build.XXXXXXXX")
trap 'rm -rf "$d"' EXIT
mkdir -p "$d/bin" "$d/test" "$d/dex" out
javac --release 8 -Xlint:-options -encoding UTF-8 -d "$d/test" src/Processor.java tests/ProcessorTest.java src/ExternalCurve.java tests/ExternalCurveTest.java
java -ea -cp "$d/test" studio.stereolab.ProcessorTest
java -ea -cp "$d/test" studio.stereolab.ExternalCurveTest
aapt2 compile --dir res -o "$d/res.zip"
aapt2 link -o "$d/base.apk" -I "$sdk" --manifest AndroidManifest.xml --java "$d/gen" "$d/res.zip"
javac --release 8 -Xlint:-options -encoding UTF-8 -cp "$sdk" -d "$d/bin" src/*.java "$d/gen/studio/stereolab/R.java"
jar cf "$d/app.jar" -C "$d/bin" .
d8 --release --min-api 26 --lib "$sdk" --output "$d/dex" "$d/app.jar"
(cd "$d/dex" && zip -0q "$d/base.apk" classes.dex)
zipalign -P 16 -f 4 "$d/base.apk" "$d/aligned.apk"
if [[ -z "${SL_STORE:-}" ]]; then
    cp "$d/aligned.apk" out/StereoLab-unsigned.apk
    echo "Unsigned APK in out. Set SL_STORE and SL_PASSWORD_FILE to sign."
    exit 0
fi
apk=out/StereoLab-Android-0.2.0.apk
apksigner sign --ks "$SL_STORE" --ks-pass "file:$SL_PASSWORD_FILE" --v4-signing-enabled false --out "$apk" "$d/aligned.apk"
apksigner verify --verbose "$apk"
shasum -a 256 "$apk"
