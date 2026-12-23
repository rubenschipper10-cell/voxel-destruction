extends SceneTree

## Frame budget check for one full cluster salvo: the shell bursts into 12
## bomblets and all of them explode within about 1 s. One run per graphics
## preset, with RESET MAP between presets. Prints worst frame, p95 and mean,
## plus how many blasts were built, and fails when the salvo goes over budget.
## Run: godot --headless --path . --script res://tools/cluster_bench.gd
## CPU-side only: the VM has no GPU.

const PRESETS := [0, 1, 2, 3]
const PRESET_NAMES := ["LOW", "MEDIUM", "HIGH", "ULTRA"]
const START := Vector3(34.0, 10.0, 34.0)
const START_VELOCITY := Vector3(0.0, -2.0, 0.0)
const DURATION := 5.0
const SETTLE := 0.6
## Worst frame and p95 budgets per preset (ms). A full 12-bomblet salvo must
## stay inside these numbers.
const WORST_BUDGET_MS := [55.0, 60.0, 60.0, 65.0]
const P95_BUDGET_MS := [8.0, 8.0, 8.2, 8.4]
const EXPECTED_BLASTS := 13

var _main: Node
var _t := 0.0
var _index := 0
var _state := "init"
var _measuring := false
var _worst := 0.0
var _deltas: Array[float] = []
var _failed := false
var _bombs_seen := 0
var _blasts := 0


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	current_scene = _main


func _process(delta: float) -> bool:
	_t += delta
	if _measuring:
		_worst = maxf(_worst, delta)
		_deltas.append(delta)
		_bombs_seen = maxi(_bombs_seen, _count_bomblets())
		if _t >= DURATION:
			_finish()
		return false
	if (_state == "init" or _state == "wait") and _t >= SETTLE:
		_begin()
	return false


func _count_bomblets() -> int:
	var n := 0
	for node in root.get_children():
		if node is VoxelProjectile and _is_bomblet(node as VoxelProjectile):
			n += 1
	# Projectiles are added under the current scene, not root.
	for node in current_scene.get_children():
		if node is VoxelProjectile and _is_bomblet(node as VoxelProjectile):
			n += 1
	return n


func _is_bomblet(p: VoxelProjectile) -> bool:
	return p.profile == "bomblet"


func _begin() -> void:
	_state = "run"
	_measuring = true
	_t = 0.0
	_worst = 0.0
	_deltas.clear()
	_bombs_seen = 0
	BlastFX.stats = {"core": 0, "smoke": 0, "ring": 0, "sparks": 0, "dust": 0}
	var q: int = int(PRESETS[_index])
	BlastFX.quality = q
	var shell := ClusterShell.new()
	_main.add_child(shell)
	shell.global_position = START
	shell.velocity = START_VELOCITY


func _finish() -> void:
	_measuring = false
	_blasts = int(BlastFX.stats.get("core", 0))
	_deltas.sort()
	var p95 := 0.0
	if not _deltas.is_empty():
		p95 = _deltas[mini(_deltas.size() - 1, int(float(_deltas.size()) * 0.95))]
	var total := 0.0
	for d in _deltas:
		total += d
	var mean := total / float(maxi(1, _deltas.size()))
	var q: int = int(PRESETS[_index])
	var worst_ms := _worst * 1000.0
	var p95_ms := p95 * 1000.0
	var budget_worst: float = float(WORST_BUDGET_MS[q])
	var budget_p95: float = float(P95_BUDGET_MS[q])
	var over := worst_ms > budget_worst or p95_ms > budget_p95
	print("CLUSTER_BENCH preset=%s bomblets=%d blasts=%d worst_frame=%.2fms p95=%.2fms mean=%.2fms frames=%d budget_worst=%.2fms budget_p95=%.2fms over=%s" % [
		PRESET_NAMES[q], _bombs_seen, _blasts, worst_ms, p95_ms, mean * 1000.0, _deltas.size(),
		budget_worst, budget_p95, "yes" if over else "no",
	])
	if over:
		push_error("cluster_bench: %s salvo over budget (worst=%.2f p95=%.2f)" % [PRESET_NAMES[q], worst_ms, p95_ms])
		_failed = true
	if _blasts < EXPECTED_BLASTS:
		push_error("cluster_bench: %s only built %d blasts, expected %d (salvo did not finish)" % [PRESET_NAMES[q], _blasts, EXPECTED_BLASTS])
		_failed = true
	_index += 1
	if _index >= PRESETS.size():
		print("CLUSTER_BENCH_DONE failed=%s" % str(_failed))
		quit(1 if _failed else 0)
		return
	_main.call("reset_map")
	_state = "wait"
	_t = 0.0
