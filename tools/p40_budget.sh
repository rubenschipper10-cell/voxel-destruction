#!/bin/bash
# Piece 10: 5-run blast and collapse frame budget with a big fire burning,
# against a same-session Piece 10 same-session baseline (Piece 9 game tree with the
# Piece 7 fire code). Only the five Piece 8 source files are reverted.
G=/tmp/godot48/Godot_v4.8-stable_linux.x86_64
cd /workspace/chats/017da0bf52b2b3719079f811 || exit 1
mkdir -p build/p40_logs
if [ "${REBUILD_BASELINE:-0}" = "1" ] || [ ! -f build/p40_baseline/project.godot ]; then
  rm -rf build/p40_baseline
  mkdir -p build/p40_baseline
  tar --exclude=./build --exclude=./.git --exclude=./release-http --exclude=./VoxelDestruction.exe -cf - . | tar -xf - -C build/p40_baseline
  # Game code is the same in both trees; the baseline keeps the pre-Piece-10
  # frame_budget_test.gd (stale frame-0 delta included) for the before/after.
  cp build/p39_baseline/tools/frame_budget_test.gd build/p40_baseline/tools/frame_budget_test.gd
fi
: > build/p40_logs/p40_budget.status
date -u +"start %Y-%m-%dT%H:%M:%SZ" >> build/p40_logs/p40_budget.status
for case in blast collapse; do
  for pair in base final; do
    if [ "$pair" = base ]; then path="build/p40_baseline"; else path="."; fi
    timeout 900 "$G" --headless --path "$path" --script res://tools/frame_budget_test.gd -- --case "$case" --runs 5 --fire > "build/p40_logs/p40_budget_${pair}_${case}.log" 2>&1
    echo "${pair}_${case} exit=$?" >> build/p40_logs/p40_budget.status
  done
done
date -u +"end %Y-%m-%dT%H:%M:%SZ" >> build/p40_logs/p40_budget.status
echo P40_BUDGET_DONE >> build/p40_logs/p40_budget.status
