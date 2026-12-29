#!/bin/sh
# Optional end-to-end match on localhost. No phone, active LAN server or UI required.
set -eu
cd "$(dirname "$0")/.."
engine="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
if [ ! -x "$engine" ]; then
    engine="$(command -v godot || command -v godot4 || true)"
fi
if [ -z "$engine" ]; then
    echo "Install Godot 4.8 or set GODOT to its executable." >&2
    exit 1
fi
if [ ! -f .godot/global_script_class_cache.cfg ] || [ ! -d .godot/imported ]; then
    "$engine" --headless --path . --import
fi
log="$(mktemp -d)"
server=
first=
second=
finish_test() {
    for pid in "$first" "$second" "$server"; do
        if [ -n "$pid" ]; then
            kill "$pid" 2>/dev/null || true
            wait "$pid" 2>/dev/null || true
        fi
    done
    rm -rf "$log"
}
trap finish_test EXIT
trap 'exit 1' INT TERM
./Server.command --bind 127.0.0.1 --port 31822 >"$log/server.log" 2>&1 &
server=$!
remaining=80
until grep -q 'DUST SERVER READY' "$log/server.log"; do
    if ! kill -0 "$server" 2>/dev/null || [ "$remaining" -le 0 ]; then
        cat "$log/server.log" >&2
        exit 1
    fi
    remaining=$((remaining - 1))
    sleep 0.1
done
"$engine" --headless --path . --script res://tests/server_walk.gd >"$log/first.log" 2>&1 &
first=$!
"$engine" --headless --path . --script res://tests/server_walk.gd >"$log/second.log" 2>&1 &
second=$!
result=0
wait "$first" || result=1
first=
wait "$second" || result=1
second=
cat "$log/server.log" "$log/first.log" "$log/second.log"
if grep -qE 'ERROR:|^FAIL' "$log"/*.log || ! grep -q '^PASS: independent' "$log/first.log" || ! grep -q '^PASS: independent' "$log/second.log"; then
    exit 1
fi
exit "$result"
