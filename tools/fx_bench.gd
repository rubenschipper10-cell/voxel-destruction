extends SceneTree

## Blast FX frame cost, one profile at a time, with no map damage.
## Run: godot --headless --path . --script res://tools/fx_bench.gd
## Prints worst / p95 / mean frame time for a rocket, a C4, the tanker and
## the nuke, plus the transparent fill the blast asked for. The VM has no
## GPU, so this is the CPU side only; the fill number is the GPU risk.

const PROFILES := ["rocket", "c4", "tanker", "nuke"]
const SPOT := Vector3(34.0, 1.5, 34.0)
const SETTLE := 2.6

var _main: Node
var _t := 0.0
var _index := 0
var _measuring := false
var _worst := 0.0
var _deltas: Array[float] = []
var _fill := 0.0
var _quads := 0


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	current_scene = _main


func _process(delta: float) -> bool:
	_t += delta
	if _measuring:
		_worst = maxf(_worst, delta)
		_deltas.append(delta)
		if _t >= SETTLE:
			_finish()
		return false
	if _t > 0.5:
		_start()
	return false


func _start() -> void:
	BlastFX.clear_all(self)
	var profile: String = PROFILES[_index]
	_t = 0.0
	_worst = 0.0
	_deltas.clear()
	_fill = 0.0
	_quads = 0
	if profile == "nuke":
		NukeFX.spawn(_main, SPOT, 13.5)
	else:
		BlastFX.spawn(_main, SPOT, profile)
	_measuring = true


func _finish() -> void:
	_measuring = false
	_deltas.sort()
	var p95 := 0.0
	if not _deltas.is_empty():
		p95 = _deltas[mini(_deltas.size() - 1, int(float(_deltas.size()) * 0.95))]
	var total := 0.0
	for d in _deltas:
		total += d
	var mean := total / float(maxi(1, _deltas.size()))
	_fill = float(BlastFX.last_fill)
	_quads = int(BlastFX.last_quads)
	var budget: float = float({"rocket": 450.0, "c4": 900.0, "tanker": 1800.0, "nuke": 3200.0}.get(PROFILES[_index], 3200.0))
	print("FX_BENCH: profile=%s worst=%.2fms p95=%.2fms mean=%.2fms frames=%d fill=%.0fm2 quads=%d budget=%.0fm2 over=%s" % [
		PROFILES[_index], _worst * 1000.0, p95 * 1000.0, mean * 1000.0,
		_deltas.size(), _fill, _quads, budget, "YES" if _fill > float(budget) else "no",
	])
	_index += 1
	_t = 0.0
	if _index >= PROFILES.size():
		quit(0)
