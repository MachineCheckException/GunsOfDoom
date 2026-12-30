#!/bin/sh
# Invoked after tools/android.sh has configured the isolated Godot editor.
set -eu
if [ "$#" != 3 ]; then
    echo "Usage: ./tools/android.sh --avd-probe full" >&2
    exit 2
fi
engine=$1
bt=$2
plan=$3
case "$plan" in
    quick|long|low15|high15|checks|full|continuity) ;;
    *) echo "Unknown probe plan: $plan" >&2; exit 2 ;;
esac
cd "$(dirname "$0")/../.."
stage=$(mktemp -d "$PWD/build/avd.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
game="$stage/game"
mkdir -p "$game/tools/avd_probe"
git rev-parse HEAD > "$stage/revision"
git archive "$(cat "$stage/revision")" project.godot export_presets.cfg art logic scenes shaders \
    tests/arena_loop.gd tests/arena_loop.gd.uid tests/frame_window.gd tests/frame_window.gd.uid \
    tests/arena_party_fixture.gd tests/arena_party_fixture.gd.uid LICENSE NOTICE.md licenses > "$stage/data.tar"
tar -xf "$stage/data.tar" -C "$game"
cp tools/avd_probe/*.gd tools/avd_probe/*.uid tools/avd_probe/probe.tscn "$game/tools/avd_probe/"
cp "$game/export_presets.cfg" "$stage/base.cfg"
touch "$game/.avd-probe-stage"
log="$PWD/build/avd-$plan.log"
: > "$log"
run_editor() {
    if ! "$engine" --headless --path "$game" "$@" >> "$log" 2>&1 || grep -qE 'ERROR:|SCRIPT ERROR:' "$log"; then
        tail -25 "$log" >&2
        exit 1
    fi
}
run_editor --script res://tools/avd_probe/prepare.gd -- "$plan"
run_editor --import
apk="$stage/probe.apk"
run_editor --export-debug "AVD Probe" "$apk"
"$bt/apksigner" verify "$apk"
"$bt/zipalign" -c -P 16 4 "$apk"
"$bt/aapt" dump badging "$apk" > "$stage/badging"
grep -q "^package: name='org.duskrelay.avdprobe'" "$stage/badging"
grep -q "^native-code: .*'arm64-v8a'" "$stage/badging"
grep -q "^native-code: .*'x86_64'" "$stage/badging"
if grep -Eq "uses-permission: name='android.permission.(INTERNET|RECORD_AUDIO)'" "$stage/badging"; then
    echo "Unexpected permission on offline probe" >&2
    exit 1
fi
dest="$PWD/build/avd-$plan.apk"
mv "$apk" "$dest"
if [ -f "$apk.idsig" ]; then
    mv "$apk.idsig" "$dest.idsig"
else
    rm -f "$dest.idsig"
fi
printf 'PASS Android emulator probe %s, source %s\n%s\n' "$plan" "$(cat "$stage/revision")" "$dest"
