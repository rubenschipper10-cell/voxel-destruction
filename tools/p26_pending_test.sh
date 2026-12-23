#!/bin/bash
# Piece 26 pending test: 5 runs smoke and 5 runs collapse for one tag.
# Usage: bash tools/p26_pending_test.sh <tag>
R=/tmp/aptroot/root
export LD_LIBRARY_PATH=$R/usr/lib/x86_64-linux-gnu PATH=$R/usr/bin:/tmp/bin:$PATH XDG_RUNTIME_DIR=/tmp/rt XKB_CONFIG_ROOT=$R/usr/share/X11/xkb
G=/tmp/godot48/Godot_v4.8-stable_linux.x86_64
LOG=build/p26_logs
TAG=${1:-base}
mkdir -p "$LOG"
cd /workspace/chats/017da0bf52b2b3719079f811 || exit 1
: > "$LOG/p26_pending_${TAG}.status"
date -u +"start %Y-%m-%dT%H:%M:%SZ" >> "$LOG/p26_pending_${TAG}.status"
for case in smoke collapse; do
  timeout 300 "$G" --headless --path . --script res://tools/frame_budget_test.gd -- --case "$case" --runs 5 > "$LOG/p26_pending_${TAG}_${case}.log" 2>&1
  echo "${TAG}_${case} exit=$?" >> "$LOG/p26_pending_${TAG}.status"
done
date -u +"end %Y-%m-%dT%H:%M:%SZ" >> "$LOG/p26_pending_${TAG}.status"
echo P26_PENDING_DONE >> "$LOG/p26_pending_${TAG}.status"
