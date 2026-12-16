#!/bin/bash
# Draws a panel, the whole board or the track map to a PNG (Renders/), with no window on screen and
# no focus taken. Nothing is launched, and macOS doesn't see another copy of Pit Wall.
#
#   Scripts/shot.sh board build.noindex/board.png
#   Scripts/shot.sh map build.noindex/map.png 600x400      # at a size, in points
#   Scripts/shot.sh                                         # what it can draw
#
# The first run downloads the race it draws from OpenF1, which takes about half a minute.
set -euo pipefail
out=${2:-}
[[ -z $out || $out = *.png ]] || { echo "The picture's name must end in .png: $out" >&2; exit 1; }
[[ -z $out || $out = /* ]] || out=$PWD/$out
cd "$(dirname "$0")/.."
source Scripts/build-tool.sh

# A render that fails leaves no older picture to mistake for it
[[ -z $out ]] || rm -f "$out"
build_tool PitWallRenders
if [ $# -ge 2 ]; then set -- "$1" "$out" "${@:3}"; fi
"$TOOL" "$@"
