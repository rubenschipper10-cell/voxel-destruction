#!/bin/bash
# Piece 30: 5-run frame budget on blast and collapse, same-session frozen baseline.
R=/tmp/aptroot/root
export LD_LIBRARY_PATH=$R/usr/lib/x86_64-linux-gnu PATH=$R/usr/bin:/tmp/bin:$PATH XDG_RUNTIME_DIR=/tmp/rt XKB_CONFIG_ROOT=$R/usr/share/X11/xkb
G=/tmp/godot48/Godot_v4.8-stable_linux.x86_64
cd /workspace/chats/017da0bf52b2b3719079f811 || exit 1
mkdir -p build/p30_logs
: > build/p30_logs/p30_budget.status
date -u +"start %Y-%m-%dT%H:%M:%SZ" >> build/p30_logs/p30_budget.status
for case in blast collapse; do
  for pair in base final; do
    if [ "$pair" = base ]; then path="build/p20_baseline/p19"; else path="."; fi
    timeout 900 "$G" --headless --path "$path" --script res://tools/frame_budget_test.gd -- --case "$case" --runs 5 > "build/p30_logs/p30_budget_${pair}_${case}.log" 2>&1
    echo "${pair}_${case} exit=$?" >> build/p30_logs/p30_budget.status
  done
done
date -u +"end %Y-%m-%dT%H:%M:%SZ" >> build/p30_logs/p30_budget.status
echo P30_BUDGET_DONE >> build/p30_logs/p30_budget.status
