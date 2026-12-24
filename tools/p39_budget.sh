#!/bin/bash
# Piece 9: 5-run blast and collapse frame budget with a big fire burning,
# against a same-session Piece 8 0.17.0 baseline (Piece 8 tree with the
# Piece 7 fire code). Only the five Piece 8 source files are reverted.
G=/tmp/godot48/Godot_v4.8-stable_linux.x86_64
cd /workspace/chats/017da0bf52b2b3719079f811 || exit 1
mkdir -p build/p39_logs
if [ "${REBUILD_BASELINE:-0}" = "1" ] || [ ! -f build/p39_baseline/project.godot ]; then
  rm -rf build/p39_baseline
  mkdir -p build/p39_baseline
  tar --exclude=./build --exclude=./.git --exclude=./release-http --exclude=./VoxelDestruction.exe -cf - . | tar -xf - -C build/p39_baseline
  cp build/p38_baseline/scripts/weapon/weapon_system.gd build/p39_baseline/scripts/weapon/weapon_system.gd
  cp tools/frame_budget_test.gd build/p39_baseline/tools/frame_budget_test.gd
fi
: > build/p39_logs/p39_budget.status
date -u +"start %Y-%m-%dT%H:%M:%SZ" >> build/p39_logs/p39_budget.status
for case in blast collapse; do
  for pair in base final; do
    if [ "$pair" = base ]; then path="build/p39_baseline"; else path="."; fi
    timeout 900 "$G" --headless --path "$path" --script res://tools/frame_budget_test.gd -- --case "$case" --runs 5 --fire > "build/p39_logs/p39_budget_${pair}_${case}.log" 2>&1
    echo "${pair}_${case} exit=$?" >> build/p39_logs/p39_budget.status
  done
done
date -u +"end %Y-%m-%dT%H:%M:%SZ" >> build/p39_logs/p39_budget.status
echo P39_BUDGET_DONE >> build/p39_logs/p39_budget.status
