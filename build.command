#!/bin/zsh
set -eu
root="${0:A:h}"
mkdir -p "$root/.build"
work="$(mktemp -d "$root/.build/export.XXXXXX")"
trap 'rm -rf "$work"' EXIT
app="$work/BellPerch.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/Sounds"
export CLANG_MODULE_CACHE_PATH="$root/.build/modules"
xcrun swiftc -O -parse-as-library -target "$(uname -m)-apple-macosx13.0" \
    "$root"/Sources/*.swift -o "$app/Contents/MacOS/BellPerch"
cp "$root/Info.plist" "$app/Contents/"
cp "$root/Assets/BellPerch.icns" "$app/Contents/Resources/"
cp "$root"/Assets/Sounds/*.wav "$root/Assets/Sounds/NOTICE.md" "$app/Contents/Resources/Sounds/"
codesign --force --sign - "$app"
if [[ -e "$root/BellPerch.app" ]]; then mv "$root/BellPerch.app" "$work/previous.app"; fi
mv "$app" "$root/BellPerch.app"
echo "已生成 $root/BellPerch.app"
