#!/bin/zsh
# Opt-in macOS 27 integration test. Requests temporary hiding for the disposable fixture only.
set -euo pipefail
setopt extendedglob
cd "$(dirname "$0")/.."
dir="$PWD/build/shelf-check"
dest="$dir/ShelfExample.app/Contents"
mkdir -p "$dest/MacOS"
cp Resources/Info.plist "$dest/Info.plist"
plutil -replace CFBundleIdentifier -string tech.stardream.shelftest.example "$dest/Info.plist"
plutil -replace CFBundleName -string ShelfExample "$dest/Info.plist"
plutil -replace CFBundleDisplayName -string 星盘菜单测试 "$dest/Info.plist"
plutil -replace CFBundleExecutable -string ShelfExample "$dest/Info.plist"
swiftc scripts/tests/ShelfFixture.swift -o "$dest/MacOS/ShelfExample"
codesign --sign - --force "$dest/.."
cp scripts/tests/ShelfIntegration.swift "$dir/main.swift"
clang -fobjc-arc -mmacosx-version-min=13.0 -I Sources/ShelfSession/include \
    -c Sources/ShelfSession/ShelfSession.m -o "$dir/bridge.o"
swiftc -j 4 -target arm64-apple-macosx13.0 -module-name ShelfIntegration \
    -I Sources/ShelfSession/include "$dir/bridge.o" \
    Sources/StarDash/*.swift~*/main.swift "$dir/main.swift" -o "$dir/test"
app="$dir/ShelfExample.app"
if [[ "${1:-}" == --installed-fixture ]]; then
    app="/Applications/StarDashShelfFixture.app"
    [[ ! -e "$app" && ! -L "$app" ]] || { echo "Fixture path already exists"; exit 2; }
    mv "$dir/ShelfExample.app" "$app"
fi
cleanup() {
    if [[ -f "$dir/fixture.pid" ]]; then
        local pid=$(cat "$dir/fixture.pid")
        if [[ "$pid" == <-> && "$(ps -p "$pid" -o comm=)" == "$app/Contents/MacOS/ShelfExample" ]]; then
            kill -TERM "$pid" || true
        fi
    fi
    if [[ "$app" != "$dir/ShelfExample.app" ]]; then
        mv "$app" "$dir/ShelfExample.app"
    fi
}
trap cleanup EXIT
open -g -n "$app" --args "$dir"
sleep 3
"$dir/test" "$app"
