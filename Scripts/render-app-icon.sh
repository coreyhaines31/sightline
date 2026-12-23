#!/bin/bash
# Renders Scripts/icon/icon.svg into the asset catalog. Needs librsvg (brew install librsvg).
set -euo pipefail
cd "$(dirname "$0")/.."
SET=Sightline/Assets.xcassets/AppIcon.appiconset
mkdir -p "$SET"
echo '{"info":{"author":"xcode","version":1}}' > Sightline/Assets.xcassets/Contents.json
images=()
for points in 16 32 128 256 512; do
  for scale in 1 2; do
    name="icon_${points}x${points}@${scale}x.png"
    pixels=$((points * scale))
    rsvg-convert -w "$pixels" -h "$pixels" Scripts/icon/icon.svg -o "$SET/$name"
    images+=("{\"idiom\":\"mac\",\"size\":\"${points}x${points}\",\"scale\":\"${scale}x\",\"filename\":\"$name\"}")
  done
done
(IFS=,; echo "{\"images\":[${images[*]}],\"info\":{\"author\":\"xcode\",\"version\":1}}") > "$SET/Contents.json"
