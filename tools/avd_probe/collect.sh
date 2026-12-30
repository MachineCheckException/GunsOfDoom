#!/bin/sh
# Reads only this test package on a running Android emulator.
set -eu
cd "$(dirname "$0")/../.."
serial=${1:-}
case "$serial" in
    emulator-[0-9]*) ;;
    *) echo "Pass an emulator serial, e.g. emulator-5554" >&2; exit 2 ;;
esac
if [ "$(adb -s "$serial" shell getprop ro.kernel.qemu | tr -d '\r')" != 1 ]; then
    echo "This collector only accepts an Android virtual device." >&2
    exit 2
fi
engine=${GODOT:-"$PWD/build/engine-android/godot"}
directory=$(mktemp -d "$PWD/build/probe-results.XXXXXXXX")
printf 'Report directory %s\n' "$directory"
for item in summary.json samples.csv; do
    adb -s "$serial" exec-out run-as org.duskrelay.avdprobe cat "files/probe/$item" > "$directory/$item"
done
"$engine" --headless --path . --script res://tools/avd_probe/check.gd -- "$directory"
