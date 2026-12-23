#!/bin/bash
# Piece 20 final LOW and ULTRA capture sets (all preset shots).
R=/tmp/aptroot/root
export LD_LIBRARY_PATH=$R/usr/lib/x86_64-linux-gnu
export PATH=$R/usr/bin:/tmp/bin:$PATH
export XDG_RUNTIME_DIR=/tmp/rt
export XKB_CONFIG_ROOT=$R/usr/share/X11/xkb
export DISPLAY=:98
export VK_ICD_FILENAMES=/tmp/vk_icd.json
G=/tmp/godot48/Godot_v4.8-stable_linux.x86_64
ROOT=/workspace/chats/017da0bf52b2b3719079f811
LOG=$ROOT/build/p20_logs
cd "$ROOT" || exit 1
: > $LOG/p20_caps.status
for preset in low ultra; do
  timeout 480 "$G" --fixed-fps 30 --rendering-driver vulkan --windowed --resolution 960x540 --path . --script res://tools/capture.gd -- --preset "$preset" > "$LOG/p20_cap_${preset}.log" 2>&1
  echo "${preset} exit=$?" >> $LOG/p20_caps.status
done
echo CAPS_DONE >> $LOG/p20_caps.status
