#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
swift build -c release
artifact_dir="$(swift build -c release --show-bin-path)"
app_dir="$PWD/build/StarDash.app"
mkdir -p "$app_dir/Contents/MacOS" "$app_dir/Contents/Resources"
cp "$artifact_dir/StarDash" "$app_dir/Contents/MacOS/StarDash"
cp Resources/Info.plist "$app_dir/Contents/Info.plist"
cp Resources/StarDashTemplate.svg "$app_dir/Contents/Resources/"
cp Resources/ThirdPartyNotices.txt "$app_dir/Contents/Resources/"
iconset="$PWD/build/AppIcon.iconset"
mkdir -p "$iconset"
sips -s format png Resources/AppIcon.svg --out "$PWD/build/AppIcon.png" >/dev/null
for size in 16 32 128 256 512; do
    base="$iconset/icon_${size}x${size}"
    sips -z "$size" "$size" build/AppIcon.png --out "$base.png" >/dev/null
    sips -z "$((size * 2))" "$((size * 2))" build/AppIcon.png --out "$base@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$app_dir/Contents/Resources/AppIcon.icns"
cp scripts/stardash "$app_dir/Contents/Resources/stardash-cli"
chmod 755 "$app_dir/Contents/Resources/stardash-cli"
mkdir -p "$app_dir/Contents/Resources/skills"
ditto skills/stardash "$app_dir/Contents/Resources/skills/stardash"
codesign --force --sign - --identifier tech.stardream.StarDash "$app_dir"
codesign --verify --strict "$app_dir"
"$app_dir/Contents/MacOS/StarDash" --self-test
"$app_dir/Contents/Resources/stardash-cli" version
printf '已构建：%s\n' "$app_dir"
