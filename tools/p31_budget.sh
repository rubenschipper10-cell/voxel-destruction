#!/bin/bash
# Piece 31: 5-run frame budget on blast and collapse, same-session frozen baseline.
G=/tmp/godot48/Godot_v4.8-stable_linux.x86_64
cd /workspace/chats/017da0bf52b2b3719079f811 || exit 1
mkdir -p build/p31_logs
: > build/p31_logs/p31_budget.status
date -u +"start %Y-%m-%dT%H:%M:%SZ" >> build/p31_logs/p31_budget.status
for case in blast collapse; do
  for pair in base final; do
    if [ "$pair" = base ]; then path="build/p31_baseline"; else path="."; fi
    timeout 900 "$G" --headless --path "$path" --script res://tools/frame_budget_test.gd -- --case "$case" --runs 5 > "build/p31_logs/p31_budget_${pair}_${case}.log" 2>&1
    echo "${pair}_${case} exit=$?" >> build/p31_logs/p31_budget.status
  done
done
date -u +"end %Y-%m-%dT%H:%M:%SZ" >> build/p31_logs/p31_budget.status
echo P31_BUDGET_DONE >> build/p31_logs/p31_budget.status
