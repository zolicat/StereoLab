#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
artifact="StereoLab-0.1.4-$(uname -m)"
out="$PWD/build"
scratch="$(mktemp -d "$out/package.XXXXXX")"
img="$scratch/$artifact.dmg"
mkdir -p "$scratch/image" "$scratch/mounted" "$scratch/test" "$scratch/screens"
ditto --norsrc "$out/StereoLab.app" "$scratch/image/StereoLab.app"
ln -s /Applications "$scratch/image/Applications"
cp README.md "$scratch/image/使用说明.md"
codesign --verify --deep --strict "$scratch/image/StereoLab.app"
hdiutil create -quiet -volname "StereoLab" -srcfolder "$scratch/image" -fs HFS+ -format UDZO "$img"
hdiutil verify "$img"
hdiutil attach -quiet -nobrowse -readonly -mountpoint "$scratch/mounted" "$img"
trap 'hdiutil detach -quiet "$scratch/mounted"' EXIT
ditto "$scratch/mounted/StereoLab.app" "$scratch/test/StereoLab.app"
codesign --verify --deep --strict --verbose=2 "$scratch/test/StereoLab.app"
cmp "$scratch/test/StereoLab.app/Contents/MacOS/StereoLab" "$out/StereoLab.app/Contents/MacOS/StereoLab"
"$scratch/test/StereoLab.app/Contents/MacOS/StereoLab" --screens "$scratch/screens"
for i in 0 1 2 3 4 5; do test -s "$scratch/screens/panel-$i.png"; done
echo "PASS launch and six panels from the installed copy"
hdiutil detach -quiet "$scratch/mounted"
trap - EXIT
cp "$img" "$out/$artifact.dmg"
shasum -a 256 "$out/$artifact.dmg"
