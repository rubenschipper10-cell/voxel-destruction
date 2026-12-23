#!/bin/bash
# Piece 26: interleaved frame budget comparison, base and final alternating.
# 10 runs per tree for blast and collapse; one run per process so the start
# and end calibration belong to that single run.
R=/tmp/aptroot/root
export LD_LIBRARY_PATH=$R/usr/lib/x86_64-linux-gnu PATH=$R/usr/bin:/tmp/bin:$PATH XDG_RUNTIME_DIR=/tmp/rt XKB_CONFIG_ROOT=$R/usr/share/X11/xkb
G=/tmp/godot48/Godot_v4.8-stable_linux.x86_64
LOG=build/p26_logs
mkdir -p "$LOG"
cd /workspace/chats/017da0bf52b2b3719079f811 || exit 1
: > "$LOG/p26_interleaved.status"
date -u +"start %Y-%m-%dT%H:%M:%SZ" >> "$LOG/p26_interleaved.status"
for case in blast collapse; do
  for rep in 1 2 3 4 5 6 7 8 9 10; do
    for pair in base final; do
      if [ "$pair" = base ]; then path="build/p20_baseline/p19"; else path="."; fi
      tag=$(printf "%02d" "$rep")
      timeout 300 "$G" --headless --path "$path" --script res://tools/frame_budget_test.gd -- --case "$case" --runs 1 > "$LOG/p26_inter_${case}_r${tag}_${pair}.log" 2>&1
      rc=$?
      echo "inter_${case}_r${tag}_${pair} exit=$rc" >> "$LOG/p26_interleaved.status"
      if [ "$rc" != 0 ]; then
        date -u +"end %Y-%m-%dT%H:%M:%SZ" >> "$LOG/p26_interleaved.status"
        echo P26_INTERLEAVED_FAILED >> "$LOG/p26_interleaved.status"
        exit 1
      fi
    done
  done
done
date -u +"end %Y-%m-%dT%H:%M:%SZ" >> "$LOG/p26_interleaved.status"
echo P26_INTERLEAVED_DONE >> "$LOG/p26_interleaved.status"
