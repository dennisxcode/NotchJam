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
# The layered icon, which macOS can tint and make clear. Needs Xcode; without
# it the flat icon stands in.
xcrun actool "$PWD/Resources/AppIcon.icon" --compile "$PWD/$app/Contents/Resources" --platform macosx \
    --minimum-deployment-target 15.0 --app-icon AppIcon --output-partial-info-plist /dev/null >/dev/null 2>&1 || true
# actool says nothing useful in its exit status, so look for what it makes.
[[ -f "$app/Contents/Resources/Assets.car" ]] || cp Resources/AppIcon.icns "$app/Contents/Resources/"
cp -R Resources/Cat Resources/Raccoon Resources/Blob Resources/Frog Resources/Speaker "$app/Contents/Resources/"
cp Helper/now-playing.pl "$app/Contents/Resources/"
# perl runs as arm64e on Apple silicon, so the helper needs that slice too.
clang -dynamiclib -fobjc-arc -fvisibility=hidden -O2 -Wall -mmacosx-version-min=15.0 \
    -arch arm64 -arch arm64e -arch x86_64 -framework Foundation \
    Helper/NowPlaying.m -o "$app/Contents/Resources/NowPlaying.dylib"
codesign --force --sign "${NOTCHJAM_IDENTITY:--}" "$app/Contents/Resources/NowPlaying.dylib"
codesign --force --sign "${NOTCHJAM_IDENTITY:--}" "$app"
echo "Built $app"
[[ "${1:-}" == "--run" ]] && open "$app" || true
