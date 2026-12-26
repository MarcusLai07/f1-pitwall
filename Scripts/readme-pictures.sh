#!/bin/bash
# Draws the README's two films and its numbered board again, into docs/media, from the race
# Scripts/shot.sh draws. Needs Node, and ffmpeg and webp from Homebrew. Takes about two minutes.
# The films are Renders/Film.swift: change what they show, and for how long, there.
# Usage: Scripts/readme-pictures.sh [folder]   (keeps the frames there, and uses them if they're there)
set -euo pipefail
cd "$(dirname "$0")/.."
media=docs/media rate=12 fade=4
work=${1:-$(mktemp -d)}
mkdir -p "$work"
[ $# -gt 0 ] || trap 'rm -rf "$work"' EXIT

# Runs things side by side; `together` waits for them all, and stops here if one failed
jobs=()
also() { "$@" & jobs+=($!); }
together() { local job; for job in "${jobs[@]}"; do wait "$job"; done; jobs=(); }

if [ ! -f "$work/numbered.png" ]; then
    source Scripts/build-tool.sh
    build_tool PitWallRenders
    # The built tool can run beside itself; only building it can't. The first run fetches the race.
    "$TOOL" numbered "$work/first.png"
    for part in 0 1 2 3; do also "$TOOL" film tour "$work/tour" $part 4; done
    also "$TOOL" film track "$work/map" 0 1
    also "$TOOL" numbered-large "$work/numbered-large.png"
    together
    mv "$work/first.png" "$work/numbered.png"
fi

# <name> <width>: the end fades into the beginning, so the film can go round. A still is for people
# who have asked their computer for less motion.
round() {
    local from="$work/$1" to="$work/$1-round" length
    mkdir -p "$to"
    length=$(find "$from" -name '*.png' | wc -l)
    ffmpeg -v error -y -framerate $rate -i "$from/%03d.png" -framerate $rate -i "$from/%03d.png" -filter_complex \
        "[0][1]xfade=fade:duration=$((fade * 1000 / rate))ms:offset=$(((length - fade) * 1000 / rate))ms,trim=start_frame=$fade:end_frame=$length,setpts=PTS-STARTPTS,scale=$2:-1:flags=lanczos" \
        -r $rate -start_number 0 "$to/%03d.png"
    cwebp -quiet -q 86 "$to/006.png" -o "$media/$1-still.webp"
}
also round tour 1280
also round map 1040
together

# The map never stops moving, so every frame is a whole picture. The tour mostly stands still, so it
# keeps only what changes. That leaves faint marks wherever a flight's changes were too small to keep,
# so it's made as a clip from each stop to the next, each starting with a whole picture, and joined.
film() { img2webp -loop 0 -lossy -m 4 -d 83 "$@" >/dev/null; }
also film -kmin 0 -kmax 1 -q 60 "$work/map-round/"*.png -o "$media/map.webp"
from=0 clips=()
for to in $(cat "$work/tour/rests.txt") 9999; do
    frames=()
    for ((i = from; i < to - fade; i++)); do
        frame="$work/tour-round/$(printf %03d "$i").png"
        if [ -f "$frame" ]; then frames+=("$frame"); else break; fi
    done
    clip="$work/clip-$(printf %03d "$from").webp"
    also film -q 66 "${frames[@]}" -o "$clip"
    clips+=("$clip")
    from=$((to - fade))
done
also cwebp -quiet -q 84 -resize 1676 0 "$work/numbered.png" -o "$media/numbered.webp"
also cwebp -quiet -q 80 -resize 1080 0 "$work/numbered-large.png" -o "$media/numbered-phone.webp"
together
node - "$media/tour.webp" "${clips[@]}" <<'JS'
// A WebP film is a header (VP8X), its settings (ANIM) and a chunk for each frame (ANMF)
const { readFileSync, writeFileSync } = require('fs')
const [to, ...clips] = process.argv.slice(2)
const chunks = clips.map(clip => {
  const file = readFileSync(clip), found = []
  for (let at = 12, size; at < file.length; at += size) {
    size = 8 + file.readUInt32LE(at + 4)
    size += size % 2
    found.push(file.subarray(at, at + size))
  }
  return found
})
const all = name => chunks.flat().filter(chunk => chunk.toString('latin1', 0, 4) === name)
const header = all('VP8X')[0]
for (const other of all('VP8X')) header[8] |= other[8]
const body = Buffer.concat([Buffer.from('WEBP'), header, all('ANIM')[0], ...all('ANMF')])
const size = Buffer.alloc(4)
size.writeUInt32LE(body.length)
writeFileSync(to, Buffer.concat([Buffer.from('RIFF'), size, body]))
JS
ls -l "$media"/{tour,map,numbered}*.webp | awk '{ print $5, $9 }'
