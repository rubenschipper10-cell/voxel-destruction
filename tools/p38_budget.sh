#!/bin/bash
# Piece 8: 5-run blast and collapse frame budget with a big fire burning,
# against a same-session pre-Piece-8 0.17.0 baseline (Piece 7 tree with the
# Piece 7 fire code). Only the five Piece 8 source files are reverted.
G=/tmp/godot48/Godot_v4.8-stable_linux.x86_64
cd /workspace/chats/017da0bf52b2b3719079f811 || exit 1
mkdir -p build/p38_logs
if [ "${REBUILD_BASELINE:-0}" = "1" ] || [ ! -f build/p38_baseline/project.godot ]; then
  rm -rf build/p38_baseline
  mkdir -p build/p38_baseline
  tar --exclude=./build --exclude=./.git --exclude=./release-http --exclude=./VoxelDestruction.exe --exclude='./tools/p38_probe*' --exclude='./tools/p38_fireprobe*' -cf - . | tar -xf - -C build/p38_baseline
  for f in scripts/world/voxel_world.gd scripts/world/collapse_manager.gd scripts/world/city_generator.gd scripts/props/prop_body.gd scripts/props/prop_manager.gd; do
    cp "build/p37_baseline/$f" "build/p38_baseline/$f"
  done
  cp tools/frame_budget_test.gd build/p38_baseline/tools/frame_budget_test.gd
fi
: > build/p38_logs/p38_budget.status
date -u +"start %Y-%m-%dT%H:%M:%SZ" >> build/p38_logs/p38_budget.status
for case in blast collapse; do
  for pair in base final; do
    if [ "$pair" = base ]; then path="build/p38_baseline"; else path="."; fi
    timeout 900 "$G" --headless --path "$path" --script res://tools/frame_budget_test.gd -- --case "$case" --runs 5 --fire > "build/p38_logs/p38_budget_${pair}_${case}.log" 2>&1
    echo "${pair}_${case} exit=$?" >> build/p38_logs/p38_budget.status
  done
done
date -u +"end %Y-%m-%dT%H:%M:%SZ" >> build/p38_logs/p38_budget.status
echo P38_BUDGET_DONE >> build/p38_logs/p38_budget.status
