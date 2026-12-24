#!/bin/bash
# Piece 8 gates: the full 37-gate list on the Piece 8 buildings and map tree.
G=/tmp/godot48/Godot_v4.8-stable_linux.x86_64
cd /workspace/chats/017da0bf52b2b3719079f811 || exit 1
LOG=build/p38_logs/${OUT:-final}
mkdir -p $LOG
[ "${RESUME:-0}" = "1" ] || : > $LOG/p38_gates.status
touch $LOG/p38_gates.status
run() {
  local name=$1; shift
  local tool=$1; shift
  if [ "${RESUME:-0}" = "1" ] && grep -q "^$name exit=0$" $LOG/p38_gates.status; then return; fi
  timeout 420 "$G" --headless --path . --script "res://tools/$tool.gd" "$@" > "$LOG/p37_gate_$name.log" 2>&1
  local rc=$?
  grep -v "^$name exit=" $LOG/p38_gates.status > $LOG/p38_gates.status.tmp || true
  mv $LOG/p38_gates.status.tmp $LOG/p38_gates.status
  echo "$name exit=$rc" >> $LOG/p38_gates.status
  echo "$name exit=$rc"
}
run crack crack_test
run damage_look damage_look_test
for i in 1 2 3; do run collapse_$i collapse_test; done
for i in 1 2 3; do run smoke_$i smoke_test; done
for i in 1 2 3; do run reaction_$i reaction_test; done
run rubble rubble_test
run destruction destruction_test
run sliding sliding_test
for i in 1 2 3; do run creep_$i creep_test; done
run fire fire_test
run spreading_fire spreading_fire_test
run map_detail map_detail_test
run weapon_models weapon_model_test
run blast_fx blast_fx_test
run vfx vfx_test
run nuke nuke_test
run stress stress_test
for i in 1 2 3; do run blast_bench_$i blast_bench; done
run fx_bench fx_bench
for i in 1 2; do run cluster_bench_$i cluster_bench; done
run destruction_bench destruction_bench
run chain chain_test
run first_shot first_shot_test
run bug_test p31_bug_test
run play_session play_session_test
run slow_motion slow_motion_test
grep -v "^P38_GATES_DONE$" $LOG/p38_gates.status > $LOG/p38_gates.status.tmp || true
mv $LOG/p38_gates.status.tmp $LOG/p38_gates.status
echo P38_GATES_DONE >> $LOG/p38_gates.status
