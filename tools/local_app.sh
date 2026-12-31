#!/bin/sh
# Local macOS development bundle using the engine already installed on this Mac.
set -eu
cd "$(dirname "$0")/.."
engine="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
if [ ! -x "$engine" ] || [ "$(uname -s)" != Darwin ]; then
    echo "This helper needs macOS and the Godot editor. Set GODOT to its executable." >&2
    exit 1
fi
root="$PWD"
mkdir -p build
touch build/.gdignore
tmp="$(mktemp -d "$root/build/staging.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
destination="$root/build/Dusk Relay.app"
if [ -e "$destination" ] && [ ! -f "$destination/Contents/Resources/DuskRelay.pck" ]; then
    echo "Destination is occupied by a different app." >&2
    exit 1
fi
app="$tmp/Dusk Relay.app"
res="$app/Contents/Resources"
mkdir -p "$app/Contents/MacOS" "$res/Licenses" "$tmp/Dusk.iconset"
"$engine" --headless --path . --import
"$engine" --headless --path . --export-pack macOS "$res/DuskRelay.pck"
"$engine" --headless --path . --script res://tools/app_resources.gd -- "$tmp"
iconutil --convert icns --output "$res/Dusk.icns" "$tmp/Dusk.iconset"
cp "$tmp/Godot.txt" LICENSE NOTICE.md licenses/*.txt "$res/Licenses/"
cp "$engine" "$app/Contents/MacOS/DuskRelay"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Dusk Relay</string>
  <key>CFBundleDisplayName</key><string>Dusk Relay</string>
  <key>CFBundleExecutable</key><string>DuskRelay</string>
  <key>CFBundleIdentifier</key><string>org.duskrelay.spillway</string>
  <key>CFBundleIconFile</key><string>Dusk.icns</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.33.0</string>
  <key>CFBundleVersion</key><string>35</string>
  <key>NSLocalNetworkUsageDescription</key><string>Connect to a Dusk Relay match on your local network.</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.action-games</string>
</dict>
</plist>
PLIST
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
# Running outside the project proves that the executable can find its own pack.
(cd "$tmp" && "$app/Contents/MacOS/DuskRelay" --headless --verbose --quit-after 3 > check.log 2>&1)
if ! grep -q 'res://logic/dust_run' "$tmp/check.log" || grep -qE 'ERROR:|SCRIPT ERROR:' "$tmp/check.log"; then
    cat "$tmp/check.log" >&2
    exit 1
fi
(cd "$tmp" && "$app/Contents/MacOS/DuskRelay" --headless --fixed-fps 70 --script "$root/tests/route.gd" > route.log 2>&1)
if ! grep -q '^PASS: extracted' "$tmp/route.log" || grep -q 'ERROR:' "$tmp/route.log"; then
    cat "$tmp/route.log" >&2
    exit 1
fi
grep '^PASS: extracted' "$tmp/route.log"
(cd "$tmp" && "$app/Contents/MacOS/DuskRelay" --headless --fixed-fps 70 --script "$root/tests/dust.gd" > dust.log 2>&1)
if [ "$(grep -c '^PASS: Dust II' "$tmp/dust.log")" != 6 ] || grep -q 'ERROR:' "$tmp/dust.log"; then
    cat "$tmp/dust.log" >&2
    exit 1
fi
grep '^PASS: Dust II' "$tmp/dust.log"
(cd "$tmp" && "$app/Contents/MacOS/DuskRelay" --headless --fixed-fps 70 --script "$root/tests/shooting.gd" -- --touch --mute > firing.log 2>&1)
if ! grep -q '^PASS: three precise rounds' "$tmp/firing.log" || grep -q 'ERROR:' "$tmp/firing.log"; then
    cat "$tmp/firing.log" >&2
    exit 1
fi
grep '^PASS: three precise rounds' "$tmp/firing.log"
(cd "$tmp" && "$app/Contents/MacOS/DuskRelay" --headless --fixed-fps 70 --script "$root/tests/armory_ui.gd" -- --mute > armory.log 2>&1)
if ! grep -q '^PASS armory' "$tmp/armory.log" || grep -q 'ERROR:' "$tmp/armory.log"; then
    cat "$tmp/armory.log" >&2
    exit 1
fi
grep '^PASS armory' "$tmp/armory.log"
(cd "$tmp" && "$app/Contents/MacOS/DuskRelay" --headless --fixed-fps 70 --script "$root/tests/aim.gd" -- --mute > aim.log 2>&1)
if ! grep -q '^PASS: .* ADS checks' "$tmp/aim.log" || grep -q 'ERROR:' "$tmp/aim.log"; then
    cat "$tmp/aim.log" >&2
    exit 1
fi
grep '^PASS: .* ADS checks' "$tmp/aim.log"
for section in menu settings gamepad; do
    (cd "$tmp" && "$app/Contents/MacOS/DuskRelay" --headless --fixed-fps 70 --script "$root/tests/$section.gd" -- --mute > "$section.log" 2>&1)
    if ! grep -q '^PASS' "$tmp/$section.log" || grep -qE 'ERROR:|^FAIL' "$tmp/$section.log"; then
        cat "$tmp/$section.log" >&2
        exit 1
    fi
    grep '^PASS' "$tmp/$section.log"
done
if [ -e "$destination" ]; then
    mv "$destination" "$tmp/previous.app"
fi
mv "$app" "$destination"
echo "$destination"
