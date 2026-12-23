#!/usr/bin/env python3
"""Piece 29 clip table: run after all five clips finish."""
import csv
import json
import os

OUT = "build/p29_clips"
NAMES = {
    "rocket": "case1_rocket_wall.mp4",
    "wall": "case2_wall_collapse.mp4",
    "barrel": "case3_barrel_row.mp4",
    "nuke": "case4_nuke.mp4",
    "metal_glass": "extra_metal_glass.mp4",
}
lines = []
for clip in ["rocket", "wall", "barrel", "nuke", "metal_glass"]:
    sp = os.path.join(OUT, f"summary_{clip}.json")
    if not os.path.exists(sp):
        continue
    s = json.load(open(sp))
    low = 1000.0
    low_f = 0
    low_t = 0.0
    below080 = 0
    rows = list(csv.DictReader(open(os.path.join(OUT, f"metrics_{clip}.csv"))))
    for r in rows:
        lb = float(r["low_bottom"])
        if lb >= 0.0 and lb < low:
            low = lb
            low_f = int(r["frame"])
            low_t = float(r["sim_s"])
        if 0.0 <= lb < 0.80:
            below080 += 1
    if low > 900.0:
        low = -1.0
    hg = s.get("heap_glass", {})
    lines.append(
        f"{clip}: {NAMES[clip]} {s['frames']} frames {s['duration_s']:.2f}s 15->20fps "
        f"wall_ms p50={s['frame_wall_ms_p50']:.0f} p95={s['frame_wall_ms_p95']:.0f} "
        f"mean={s['frame_wall_ms_mean']:.0f} max={s['frame_wall_ms_max']:.0f} "
        f"over33={s['frames_over_33ms']} bodies_low_min={low:.2f}@f{low_f}({low_t:.2f}s) "
        f"below080={below080} floor={s['floor_breach_frames']}f/{s['floor_breach_bodies']}b/{s['floor_breach_max_depth']:.2f}m "
        f"proxy={s['solid_inside_frames']}f/{s['solid_inside_bodies']}b/{s['solid_inside_max_speed']:.2f}m/s "
        f"real={s['solid_overlap_body_frames']}bf/{s['solid_overlap_bodies']}b/{s['solid_overlap_pairs']}p/"
        f"{s['solid_overlap_frames']}fr/{s['solid_overlap_max_depth']:.2f}m/{s['solid_overlap_max_speed']:.2f}m/s "
        f"floor_ov={s['solid_overlap_floor_frames']} "
        f"heapglass={hg.get('transparent', 0)}/{hg.get('glass_instances', 0)} "
        f"pickms={hg.get('pick_ms_max', 0.0):.2f}"
    )
open(os.path.join(OUT, "clip_table.txt"), "w").write("\n".join(lines) + "\n")
print("\n".join(lines))
