#!/bin/zsh
# Builds build/NotchJam.app. Pass --run to open it afterwards.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release --product NotchJam
app=build/NotchJam.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/NotchJam" "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
cp -R Resources/Cat "$app/Contents/Resources/"
codesign --force --sign "${NOTCHJAM_IDENTITY:--}" "$app"
echo "Built $app"
[[ "${1:-}" == "--run" ]] && open "$app" || true
