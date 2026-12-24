#!/bin/bash
# Renders Assets/logo.svg into Resources/AppIcon.icns.
set -euo pipefail
cd "$(dirname "$0")/.."

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
iconset="$work/AppIcon.iconset"
mkdir "$iconset"

# Draws the logo anew for every size, so that the small ones are sharp, too.
draw() {
    sips --setProperty format png --resampleHeightWidth "$1" "$1" Assets/logo.svg --out "$iconset/$2.png" > /dev/null
}

for points in 16 32 128 256 512; do
    draw "$points" "icon_${points}x$points"
    draw "$((2 * points))" "icon_${points}x$points@2x"
done
iconutil --convert icns --output Resources/AppIcon.icns "$iconset"
