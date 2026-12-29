#!/bin/sh
set -eu
cd "$(dirname "$0")"
engine="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
if [ ! -x "$engine" ]; then
    engine="$(command -v godot || command -v godot4 || true)"
fi
if [ -z "$engine" ]; then
    echo "Install Godot 4.8 or set GODOT to the path of its executable." >&2
    exit 1
fi
if [ ! -f .godot/global_script_class_cache.cfg ] || [ ! -d .godot/imported ]; then
    "$engine" --headless --path . --import
fi
exec "$engine" --path . -- "$@"
