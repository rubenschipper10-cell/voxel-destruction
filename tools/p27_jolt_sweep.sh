#!/bin/bash
# Piece 27 Jolt contact sweep: one probe run on rocket/wall/nuke per setting.
R=/tmp/aptroot/root
export LD_LIBRARY_PATH=$R/usr/lib/x86_64-linux-gnu PATH=$R/usr/bin:/tmp/bin:$PATH XDG_RUNTIME_DIR=/tmp/rt XKB_CONFIG_ROOT=$R/usr/share/X11/xkb DISPLAY=:98 VK_ICD_FILENAMES=/tmp/vk_icd.json
G=/tmp/godot48/Godot_v4.8-stable_linux.x86_64
PROJ=project.godot
cp "$PROJ" build/p27_trace/project_base.godot
mkdir -p build/p27_sweep/tmp build/p27_trace
: > build/p27_sweep/status.txt
run_tag() {
  local tag=$1
  mkdir -p "build/p27_sweep/$tag"
  for clip in rocket wall nuke; do
    timeout 90 "$G" --fixed-fps 30 --rendering-driver vulkan --windowed --resolution 960x540 --path . --script res://tools/p25_clip_probe.gd -- --clip "$clip" --preset medium --outdir build/p27_sweep/tmp > "build/p27_sweep/$tag/$clip.log" 2>&1
    cp "build/p27_sweep/tmp/summary_${clip}.json" "build/p27_sweep/$tag/summary_${clip}.json" 2>/dev/null
    echo "$tag $clip rc=$?" >> build/p27_sweep/status.txt
  done
}
set_settings() {
  cp build/p27_trace/project_base.godot "$PROJ"
  if [ -n "$1" ]; then
    sed -i "/3d\/physics_engine=\"Jolt Physics\"/a $1" "$PROJ"
  fi
}
set_settings ""; run_tag base
set_settings 'jolt_physics_3d/simulation/velocity_steps=16'; run_tag v16
set_settings 'jolt_physics_3d/simulation/position_steps=4'; run_tag p4
set_settings $'jolt_physics_3d/simulation/velocity_steps=16\njolt_physics_3d/simulation/position_steps=4'; run_tag v16p4
set_settings $'jolt_physics_3d/simulation/velocity_steps=20\njolt_physics_3d/simulation/position_steps=6'; run_tag v20p6
set_settings $'jolt_physics_3d/simulation/penetration_slop=0.005\njolt_physics_3d/simulation/speculative_contact_distance=0.05'; run_tag slop
set_settings 'jolt_physics_3d/collisions/collision_margin_fraction=0.12'; run_tag margin12
set_settings 'jolt_physics_3d/collisions/collision_margin_fraction=0.16'; run_tag margin16
set_settings 'jolt_physics_3d/simulation/speculative_contact_distance=0.06'; run_tag spec06
cp build/p27_trace/project_base.godot "$PROJ"
rm -rf build/p27_sweep/tmp
echo P27_SWEEP_DONE >> build/p27_sweep/status.txt
