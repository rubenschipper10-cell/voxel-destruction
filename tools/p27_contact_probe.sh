#!/bin/bash
# Piece 27 contact probe: each of the five clips 3 times with the fast probe
# (same overlap sensor, 3D drawing disabled). Writes one summary per run.
# Usage: bash tools/p27_contact_probe.sh <tag>
R=/tmp/aptroot/root
export LD_LIBRARY_PATH=$R/usr/lib/x86_64-linux-gnu PATH=$R/usr/bin:/tmp/bin:$PATH XDG_RUNTIME_DIR=/tmp/rt XKB_CONFIG_ROOT=$R/usr/share/X11/xkb DISPLAY=:98 VK_ICD_FILENAMES=/tmp/vk_icd.json
G=/tmp/godot48/Godot_v4.8-stable_linux.x86_64
LOG=build/p27_logs
TAG=${1:-base}
OUT=build/p27_probe/$TAG
mkdir -p "$LOG" "$OUT/tmp"
cd /workspace/chats/017da0bf52b2b3719079f811 || exit 1
: > "$LOG/p27_probe_${TAG}.status"
date -u +"start %Y-%m-%dT%H:%M:%SZ" >> "$LOG/p27_probe_${TAG}.status"
for clip in barrel metal_glass nuke rocket wall; do
  for rep in 1 2 3; do
    timeout 150 "$G" --fixed-fps 30 --rendering-driver vulkan --windowed --resolution 960x540 --path . --script res://tools/p25_clip_probe.gd -- --clip "$clip" --preset medium --outdir "$OUT/tmp" > "$OUT/run_${clip}_${rep}.log" 2>&1
    rc=$?
    cp "$OUT/tmp/summary_${clip}.json" "$OUT/summary_${clip}_r${rep}.json" 2>/dev/null
    echo "${clip}_r${rep} exit=$rc" >> "$LOG/p27_probe_${TAG}.status"
  done
done
rm -rf "$OUT/tmp"
date -u +"end %Y-%m-%dT%H:%M:%SZ" >> "$LOG/p27_probe_${TAG}.status"
echo P27_PROBE_DONE >> "$LOG/p27_probe_${TAG}.status"
