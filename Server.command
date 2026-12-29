#!/bin/sh
set -eu
cd "$(dirname "$0")"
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
if [ "${1:-}" = "--background" ]; then
    shift
    bundle=${engine%/Contents/MacOS/*}
    if [ "$(uname -s)" != Darwin ] || [ "$bundle" = "$engine" ] || [ ! -d "$bundle" ]; then
        echo "For --background use Godot.app on macOS, or run ./Server.command in a terminal." >&2
        exit 1
    fi
    mkdir -p build
    touch build/.gdignore
    log="$PWD/build/dedicated.log"
    if ./StopServer.command --status 2>/dev/null; then exit 0; fi
    : > "$log"
    open -g -n "$bundle" --args --headless --audio-driver Dummy --log-file "$log" \
        --path "$PWD" --script res://server/launch.gd -- "$@"
    tries=80
    while [ "$tries" -gt 0 ]; do
        if grep -q '^DUST SERVER PID ' "$log"; then
            grep '^DUST SERVER' "$log"
            exit 0
        fi
        if grep -qE 'ERROR:|Cannot start Dust II|Usage:' "$log"; then break; fi
        tries=$((tries - 1))
        sleep 0.1
    done
    cat "$log" >&2
    exit 1
fi
exec "$engine" --headless --path "$PWD" --script res://server/launch.gd -- "$@"
