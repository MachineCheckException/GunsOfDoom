#!/bin/sh
# Stop only the background instance started in this project folder.
set -eu
cd "$(dirname "$0")"
log="$PWD/build/dedicated.log"
inactive() { echo "No background Dusk Relay server in this folder." >&2; exit 1; }
[ -f "$log" ] || inactive
pid="$(awk '/^DUST SERVER PID [0-9]+$/ {id=$4} END {print id}' "$log")"
case "$pid" in ''|*[!0-9]*|0|1) inactive ;; esac
command_line="$(ps -ww -p "$pid" -o command=)" || inactive
case "$command_line" in
    *"--headless --audio-driver Dummy --log-file $log --path $PWD --script res://server/launch.gd"*) ;;
    *) inactive ;;
esac
if [ "${1:-}" = "--status" ]; then
    grep '^DUST SERVER' "$log"
    exit 0
fi
kill -TERM "$pid"
echo "Dusk Relay server stopped."
