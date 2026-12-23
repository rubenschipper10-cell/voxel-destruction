#!/bin/bash
R=/tmp/aptroot/root
export LD_LIBRARY_PATH=$R/usr/lib/x86_64-linux-gnu PATH=$R/usr/bin:/tmp/bin:$PATH XDG_RUNTIME_DIR=/tmp/rt XKB_CONFIG_ROOT=$R/usr/share/X11/xkb
G=/tmp/godot48/Godot_v4.8-stable_linux.x86_64
LOG=build/p30_logs
export DISPLAY=:98 VK_ICD_FILENAMES=/tmp/vk_icd.json
cd /workspace/chats/017da0bf52b2b3719079f811 || exit 1
mkdir -p $LOG
: > $LOG/p30_caps.status
for preset in low medium high ultra; do
  timeout 600 "$G" --fixed-fps 30 --rendering-driver vulkan --windowed --resolution 960x540 --path . --script res://tools/capture.gd -- --preset "$preset" > "$LOG/p30_cap_${preset}.log" 2>&1
  echo "${preset} exit=$?" >> $LOG/p30_caps.status
done
echo P30_CAPS_DONE >> $LOG/p30_caps.status
