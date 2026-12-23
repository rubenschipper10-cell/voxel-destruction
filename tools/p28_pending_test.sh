#!/bin/bash
# Piece 28 pending test: 10 runs smoke and 10 runs collapse for one tag.
# Usage: bash tools/p28_pending_test.sh <tag> <runs>
R=/tmp/aptroot/root
export LD_LIBRARY_PATH=$R/usr/lib/x86_64-linux-gnu PATH=$R/usr/bin:/tmp/bin:$PATH XDG_RUNTIME_DIR=/tmp/rt XKB_CONFIG_ROOT=$R/usr/share/X11/xkb
G=/tmp/godot48/Godot_v4.8-stable_linux.x86_64
LOG=build/p28_logs
TAG=${1:-base}
RUNS=${2:-10}
mkdir -p "$LOG"
: > "$LOG/p28_pending_${TAG}.status"
date -u +"start %Y-%m-%dT%H:%M:%SZ" >> "$LOG/p28_pending_${TAG}.status"
for case in smoke collapse; do
  timeout 480 "$G" --headless --path . --script res://tools/frame_budget_test.gd -- --case "$case" --runs "$RUNS" > "$LOG/p28_pending_${TAG}_${case}.log" 2>&1
  echo "${TAG}_${case} exit=$?" >> "$LOG/p28_pending_${TAG}.status"
done
date -u +"end %Y-%m-%dT%H:%M:%SZ" >> "$LOG/p28_pending_${TAG}.status"
echo P28_PENDING_DONE >> "$LOG/p28_pending_${TAG}.status"
