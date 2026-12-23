#!/bin/bash
R=/tmp/aptroot/root
export LD_LIBRARY_PATH=$R/usr/lib/x86_64-linux-gnu PATH=$R/usr/bin:/tmp/bin:$PATH XDG_RUNTIME_DIR=/tmp/rt XKB_CONFIG_ROOT=$R/usr/share/X11/xkb
G=/tmp/godot48/Godot_v4.8-stable_linux.x86_64
cd /workspace/chats/017da0bf52b2b3719079f811 || exit 1
LOG=build/p26_logs
mkdir -p $LOG
[ "${RESUME:-0}" = "1" ] || : > $LOG/p26_gates.status
touch $LOG/p26_gates.status
run() {
  local name=$1; shift
  local tool=$1; shift
  if [ "${RESUME:-0}" = "1" ] && grep -q "^$name exit=0$" $LOG/p26_gates.status; then return; fi
  timeout 420 "$G" --headless --path . --script "res://tools/$tool.gd" "$@" > "$LOG/p26_gate_$name.log" 2>&1
  local rc=$?
  grep -v "^$name exit=" $LOG/p26_gates.status > $LOG/p26_gates.status.tmp || true
  mv $LOG/p26_gates.status.tmp $LOG/p26_gates.status
  echo "$name exit=$rc" >> $LOG/p26_gates.status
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
export DISPLAY=:98 VK_ICD_FILENAMES=/tmp/vk_icd.json
if ! { [ "${RESUME:-0}" = "1" ] && grep -q "^capture_check exit=0$" $LOG/p26_gates.status; }; then
  timeout 300 "$G" --fixed-fps 30 --rendering-driver vulkan --windowed --resolution 960x540 --path . --script res://tools/capture.gd -- --preset low --shot hammer > $LOG/p26_gate_capture_check.log 2>&1
  rc=$?
  grep -v "^capture_check exit=" $LOG/p26_gates.status > $LOG/p26_gates.status.tmp || true
  mv $LOG/p26_gates.status.tmp $LOG/p26_gates.status
  echo "capture_check exit=$rc" >> $LOG/p26_gates.status
fi
grep -v "^P26_GATES_DONE$" $LOG/p26_gates.status > $LOG/p26_gates.status.tmp || true
mv $LOG/p26_gates.status.tmp $LOG/p26_gates.status
echo P26_GATES_DONE >> $LOG/p26_gates.status
