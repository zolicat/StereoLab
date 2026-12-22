#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
export CLANG_MODULE_CACHE_PATH="$PWD/build/cache"
swift=(swiftc -swift-version 5 -target "$(uname -m)-apple-macosx14.2" -I build -L build)
cpp=(clang++ -std=c++17 -O2 -mmacosx-version-min=14.2 -fobjc-arc)
for mod in MomentumCore MomentumBluetooth; do
  if [[ ! -f build/lib$mod.a ]] || [[ -n "$(find Vendor/$mod -type f -newer build/lib$mod.a -print -quit)" ]]; then
    "${swift[@]}" -parse-as-library -O -emit-module -module-name "$mod" -emit-module-path "build/$mod.swiftmodule" -emit-library -static Vendor/"$mod"/*.swift -o "build/lib$mod.a"
  fi
done
"${cpp[@]}" -c Engine.mm -o build/Engine.o
links=(-framework Foundation -framework CoreAudio -framework AudioToolbox)
bt=(-lMomentumBluetooth -lMomentumCore -framework IOBluetooth)
"${swift[@]}" -parse-as-library Vendor/CoreTests/main.swift "${bt[@]}" -o build/ProtocolTests
./build/ProtocolTests > build/protocol.log
grep -c PASS build/protocol.log
if [[ "${1:-}x" == "vendorx" ]]; then exit; fi
"${cpp[@]}" Tests/AudioTests.mm "${links[@]}" -o build/AudioTests
./build/AudioTests
"${cpp[@]}" Tests/SilentTest.mm build/Engine.o "${links[@]}" -o build/SilentTest
"${swift[@]}" -parse-as-library -import-objc-header Bridge.h -D TEST_MODEL Tests/ModelTests.swift Settings.swift Device.swift App.swift Panels.swift build/Engine.o "${bt[@]}" -lc++ "${links[@]}" -o build/ModelTests
./build/ModelTests --screens
app=build/StereoLab.app/Contents
mkdir -p "$app/MacOS" "$app/Resources"
cp Info.plist "$app/"
cp Vendor/LICENSE "$app/Resources/M4-Companion-LICENSE.txt"
cp README.md "$app/Resources/"
if [[ ! -e build/StereoLab.icns || Icon.swift -nt build/StereoLab.icns ]]; then
  mkdir -p build/StereoLab.iconset
  swift Icon.swift
  iconutil -c icns build/StereoLab.iconset
fi
cp build/StereoLab.icns "$app/Resources/"
"${swift[@]}" -parse-as-library -O -import-objc-header Bridge.h App.swift Settings.swift Device.swift Panels.swift build/Engine.o -lc++ "${links[@]}" "${bt[@]}" -o "$app/MacOS/StereoLab"
codesign --force --sign - --timestamp=none build/StereoLab.app
codesign --verify --deep --strict --verbose=2 build/StereoLab.app
