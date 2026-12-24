#!/bin/bash
# Piece 5: 5-run blast and collapse frame budget with a live warehouse fire,
# against the same-session frozen pre-Piece-5 baseline.
G=/tmp/godot48/Godot_v4.8-stable_linux.x86_64
cd /workspace/chats/017da0bf52b2b3719079f811 || exit 1
mkdir -p build/p35_logs
cp tools/frame_budget_test.gd build/p35_baseline/tools/frame_budget_test.gd
: > build/p35_logs/p35_budget.status
date -u +"start %Y-%m-%dT%H:%M:%SZ" >> build/p35_logs/p35_budget.status
for case in blast collapse; do
  for pair in base final; do
    if [ "$pair" = base ]; then path="build/p35_baseline"; else path="."; fi
    timeout 900 "$G" --headless --path "$path" --script res://tools/frame_budget_test.gd -- --case "$case" --runs 5 --fire > "build/p35_logs/p35_budget_${pair}_${case}.log" 2>&1
    echo "${pair}_${case} exit=$?" >> build/p35_logs/p35_budget.status
  done
done
date -u +"end %Y-%m-%dT%H:%M:%SZ" >> build/p35_logs/p35_budget.status
echo P35_BUDGET_DONE >> build/p35_logs/p35_budget.status
