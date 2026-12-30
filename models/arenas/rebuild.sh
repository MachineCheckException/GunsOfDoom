#!/bin/sh
# Offline art build. Run from any directory with Godot 4.8, Blender 5.2
# and Python 3 + Pillow. Scratch outputs stay outside all game exports.
set -eu
cd "$(dirname "$0")/../.."
name="${1:?pass the folder name of the arena}"
scratch="${ARENA_SCRATCH:-$PWD/.work/road/arenas}"
: "${GODOT:=godot}" "${BLENDER:=blender}" "${PYTHON:=python3}"
"$GODOT" --headless --path . --script res://models/arenas/bake.gd -- "$name" prepare "$scratch"
"$PYTHON" models/arenas/paint.py "$scratch/$name"
"$BLENDER" --background --factory-startup --python-exit-code 1 \
    --python models/arenas/forge.py -- "$scratch/$name"
"$GODOT" --headless --path . --script res://models/arenas/bake.gd -- "$name" finish "$scratch"
