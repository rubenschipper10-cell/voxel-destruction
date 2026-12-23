#!/bin/bash
# Piece 27 Jolt combo screen on current source: one run, all five clips, per combo.
R=/tmp/aptroot/root
export LD_LIBRARY_PATH=$R/usr/lib/x86_64-linux-gnu PATH=$R/usr/bin:/tmp/bin:$PATH XDG_RUNTIME_DIR=/tmp/rt XKB_CONFIG_ROOT=$R/usr/share/X11/xkb DISPLAY=:98 VK_ICD_FILENAMES=/tmp/vk_icd.json
G=/tmp/godot48/Godot_v4.8-stable_linux.x86_64
cp project.godot build/p27_test/project_base.godot
mkdir -p build/p27_test/combo
set_settings() {
  cp build/p27_test/project_base.godot project.godot
  if [ -n "$1" ]; then sed -i "/3d\/physics_engine=\"Jolt Physics\"/a $1" project.godot; fi
}
run_tag() {
  local tag=$1
  local out="build/p27_test/combo/$tag"
  mkdir -p "$out/tmp"
  for c in barrel metal_glass nuke rocket wall; do
    timeout 120 "$G" --fixed-fps 30 --rendering-driver vulkan --windowed --resolution 960x540 --path . --script res://tools/p25_clip_probe.gd -- --clip "$c" --preset medium --outdir "$out/tmp" > "$out/$c.log" 2>&1
    cp "$out/tmp/summary_${c}.json" "$out/summary_${c}.json" 2>/dev/null
  done
  rm -rf "$out/tmp"
  echo "$tag done $(date -u +%H:%M:%S)" >> build/p27_test/combo/status.txt
}
: > build/p27_test/combo/status.txt
set_settings $'jolt_physics_3d/simulation/velocity_steps=16\njolt_physics_3d/simulation/position_steps=4'; run_tag v16p4
set_settings $'jolt_physics_3d/simulation/velocity_steps=16\njolt_physics_3d/simulation/position_steps=4\njolt_physics_3d/simulation/penetration_slop=0.005\njolt_physics_3d/simulation/speculative_contact_distance=0.05'; run_tag v16p4_slop
set_settings $'jolt_physics_3d/simulation/velocity_steps=16\njolt_physics_3d/simulation/position_steps=4\njolt_physics_3d/collisions/collision_margin_fraction=0.16\njolt_physics_3d/simulation/speculative_contact_distance=0.06'; run_tag v16p4_m16s06
set_settings $'jolt_physics_3d/simulation/velocity_steps=16\njolt_physics_3d/simulation/position_steps=4\njolt_physics_3d/simulation/penetration_slop=0.01\njolt_physics_3d/simulation/speculative_contact_distance=0.08\njolt_physics_3d/collisions/collision_margin_fraction=0.14'; run_tag v16p4_combo
cp build/p27_test/project_base.godot project.godot
echo P27_COMBO_DONE >> build/p27_test/combo/status.txt
