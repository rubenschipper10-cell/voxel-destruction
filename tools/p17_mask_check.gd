extends SceneTree
func _initialize() -> void:
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	await process_frame
	await process_frame
	var w = main.get_node("VoxelWorld")
	var a := Vector3(34.0, 1.5, 34.0)
	w.destroy_sphere(a, 3.0)
	w.destroy_impact(a + Vector3(2.2, 0.8, 0.6), Vector3(0.8, 0.1, 0.6).normalized(), 2.4, 2.0, 5)
	w.destroy_sphere(a + Vector3(-1.8, 0.4, 2.0), 2.0)
	for i in 30:
		await process_frame
	var bad := 0
	var cw := 4
	for cz in 4:
		for cx in 4:
			var c = w.chunks[cz * cw + cx]
			var cells: PackedByteArray = c.cells
			var n_rows := 3072
			var n_blocks := 24576
			var erowm := PackedInt32Array(); erowm.resize(n_rows); erowm.fill(0)
			var erowd := PackedByteArray(); erowd.resize(n_rows); erowd.fill(0)
			var ebm := PackedByteArray(); ebm.resize(n_blocks); ebm.fill(0)
			var ebd := PackedByteArray(); ebd.resize(n_blocks); ebd.fill(0)
			var ebp := PackedInt32Array(); ebp.resize(n_blocks); ebp.fill(0)
			var erb := PackedInt64Array(); erb.resize(7 * n_rows); erb.fill(0)
			var gx0 := cx << 6
			var gz0 := cz << 6
			for lz in 64:
				for ly in 48:
					var row := lz * 48 + ly
					var base := (lz * 48 + ly) * 64
					for lx in 64:
						var m := int(cells[base + lx])
						if m == 0:
							continue
						var widx := gx0 + lx + 256 * (ly + 48 * (gz0 + lz))
						var dl := clampi(int(w._damage[widx]), 0, 2)
						erowm[row] |= 1 << m
						if dl > 0:
							erowd[row] |= 1 << dl
						var bi := row * 8 + (lx >> 3)
						ebm[bi] |= 1 << m
						if dl > 0:
							ebd[bi] |= 1 << dl
						ebp[bi] += 1 << ((m - 1) * 4)
						if dl > 0:
							ebp[bi] += 1 << (24 + (dl - 1) * 4)
						erb[m * n_rows + row] |= 1 << lx
			var ok := true
			for i in n_rows:
				if c._row_mats[i] != erowm[i] or c._row_dmg[i] != erowd[i]:
					ok = false
					break
			if ok:
				for i in n_blocks:
					if c._block_mats[i] != ebm[i] or c._block_dmg[i] != ebd[i] or c._block_pack[i] != ebp[i]:
						ok = false
						break
			if ok:
				for i in 7 * n_rows:
					if c._row_bits[i] != erb[i]:
						ok = false
						break
			if not ok:
				bad += 1
				print("BAD chunk ", cx, ",", cz)
	print("P17_MASK_CHECK bad=%d" % bad)
	quit()
