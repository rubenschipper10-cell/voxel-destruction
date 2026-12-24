#!/bin/bash
# Piece 7: 5-run blast and collapse frame budget with a big fire burning,
# against a same-session 0.17.0 baseline that has the old fire code
# (fire_system.gd, fire_fx.gd, shaders/fire_puff.gdshader from the frozen
# pre-Piece-5 copy, which never changed between 0.16.0 and Piece 6).
G=/tmp/godot48/Godot_v4.8-stable_linux.x86_64
cd /workspace/chats/017da0bf52b2b3719079f811 || exit 1
mkdir -p build/p37_logs
if [ "${REBUILD_BASELINE:-0}" = "1" ] || [ ! -f build/p37_baseline/project.godot ]; then
  rm -rf build/p37_baseline
  mkdir -p build/p37_baseline
  tar --exclude=./build --exclude=./.git --exclude=./release-http --exclude=./VoxelDestruction.exe -cf - . | tar -xf - -C build/p37_baseline
  cp build/p35_baseline/scripts/fx/fire_system.gd build/p37_baseline/scripts/fx/fire_system.gd
  cp build/p35_baseline/scripts/fx/fire_fx.gd build/p37_baseline/scripts/fx/fire_fx.gd
  cp build/p35_baseline/shaders/fire_puff.gdshader build/p37_baseline/shaders/fire_puff.gdshader
  rm -f build/p37_baseline/tools/p37_probe*.gd build/p37_baseline/tools/p37_probe*.uid
fi
cp tools/frame_budget_test.gd build/p37_baseline/tools/frame_budget_test.gd
: > build/p37_logs/p37_budget.status
date -u +"start %Y-%m-%dT%H:%M:%SZ" >> build/p37_logs/p37_budget.status
for case in blast collapse; do
  for pair in base final; do
    if [ "$pair" = base ]; then path="build/p37_baseline"; else path="."; fi
    timeout 900 "$G" --headless --path "$path" --script res://tools/frame_budget_test.gd -- --case "$case" --runs 5 --fire > "build/p37_logs/p37_budget_${pair}_${case}.log" 2>&1
    echo "${pair}_${case} exit=$?" >> build/p37_logs/p37_budget.status
  done
done
date -u +"end %Y-%m-%dT%H:%M:%SZ" >> build/p37_logs/p37_budget.status
echo P37_BUDGET_DONE >> build/p37_logs/p37_budget.status
