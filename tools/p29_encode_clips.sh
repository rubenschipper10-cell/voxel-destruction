#!/bin/bash
# Piece 28 clip encoder: 15 captured fps -> 20 fps playback with held frames.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 1
FF="build/p20_tools/ffmpeg-7.0.2-amd64-static/ffmpeg"
FP="build/p20_tools/ffmpeg-7.0.2-amd64-static/ffprobe"
OUT="build/p29_clips"
encode() {
  local clip=$1; local name=$2
  local dir="$OUT/frames/$clip"
  local n=$(ls "$dir"/*.png 2>/dev/null | wc -l)
  if [ "$n" -lt 2 ]; then echo "ENCODE: skip $clip (no frames)"; return 1; fi
  "$FF" -y -hide_banner -loglevel error -framerate 15 -i "$dir/%04d.png" \
    -vf "fps=20" -c:v libx264 -preset medium -crf 20 -pix_fmt yuv420p \
    -movflags +faststart "$OUT/$name" > "$OUT/encode_$clip.log" 2>&1
  local rc=$?
  local info=$("$FP" -v error -select_streams v:0 -show_entries stream=width,height,r_frame_rate,nb_frames,duration -of default=noprint_wrappers=1 "$OUT/$name" 2>/dev/null | tr '\n' ' ')
  echo "ENCODE $clip -> $OUT/$name rc=$rc frames=$n $info"
  return $rc
}
encode rocket  case1_rocket_wall.mp4
encode wall    case2_wall_collapse.mp4
encode barrel  case3_barrel_row.mp4
encode nuke    case4_nuke.mp4
encode metal_glass extra_metal_glass.mp4
