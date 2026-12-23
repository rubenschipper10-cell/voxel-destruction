#!/bin/bash
# Piece 29: re-render clips affected by the glass and metal shader edits.
R=/tmp/aptroot/root
export LD_LIBRARY_PATH=$R/usr/lib/x86_64-linux-gnu PATH=$R/usr/bin:/tmp/bin:$PATH XDG_RUNTIME_DIR=/tmp/rt XKB_CONFIG_ROOT=$R/usr/share/X11/xkb DISPLAY=:98 VK_ICD_FILENAMES=/tmp/vk_icd.json
G=/tmp/godot48/Godot_v4.8-stable_linux.x86_64
cd /workspace/chats/017da0bf52b2b3719079f811 || exit 1
mkdir -p build/p29_clips build/p29_logs
: > build/p29_clips/status.txt
run_clip() {
  local c=$1
  rm -rf "build/p29_clips/frames/$c"
  mkdir -p "build/p29_clips/frames/$c"
  timeout 900 "$G" --fixed-fps 30 --rendering-driver vulkan --windowed --resolution 960x540 --path . --script res://tools/p20_clip_capture.gd -- --clip "$c" --preset medium --outdir build/p29_clips > "build/p29_logs/p29_clip_${c}.log" 2>&1
  echo "${c} exit=$? frames=$(ls build/p29_clips/frames/$c/*.png 2>/dev/null | wc -l)" >> build/p29_clips/status.txt
}
run_clip rocket &
p1=$!
run_clip wall &
p2=$!
wait $p1 $p2
run_clip metal_glass
echo P29_CLIPS_DONE >> build/p29_clips/status.txt
