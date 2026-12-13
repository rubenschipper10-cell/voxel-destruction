class_name Updater
extends Node

## Silent update check and self-update for the Windows build.
##
## The game reads version.json from the latest GitHub release. If the new
## version is higher, it downloads the new exe and swaps it in with a small
## .cmd that waits for this process to exit. Every network step is async and
## every failure is quiet: the game stays playable offline.

signal update_found(version: String)
signal update_none
signal progress(received: int, total: int)
signal failed(message: String)

const VERSION_URL := "https://github.com/rubenschipper10-cell/voxel-destruction/releases/latest/download/version.json"
const ASSET_BASE := "https://github.com/rubenschipper10-cell/voxel-destruction/releases/latest/download/"

static var current_version := ""

var _http: HTTPRequest
var _download: HTTPRequest
var _latest := {}
var _checking := false
var _manual := false
var _last_got := -1
var _last_progress_usec := 0


func _ready() -> void:
	add_to_group("updater")
	# The check and the download must keep going while the Esc panel is open.
	process_mode = Node.PROCESS_MODE_ALWAYS
	current_version = running_version()
	_http = HTTPRequest.new()
	_http.timeout = 8.0
	_http.request_completed.connect(_on_version_done)
	add_child(_http)
	if DisplayServer.get_name() == "headless":
		return
	# Never block the start: check after the first seconds, in the background.
	get_tree().create_timer(1.5).timeout.connect(check)


## The one version number of the game: application/config/version.
static func running_version() -> String:
	return str(ProjectSettings.get_setting("application/config/version", "0.0.0"))


## Starts a quiet check. On failure nothing is shown.
func check() -> void:
	if _http == null or _checking:
		return
	_checking = true
	var err := _http.request(VERSION_URL)
	if err != OK:
		_checking = false
		if _manual:
			_manual = false
			emit_signal("failed", "Could not check for updates.")


## The button in the Esc panel uses this, so it can answer with a short line.
func check_manual() -> void:
	_manual = true
	check()


func _on_version_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_checking = false
	var was_manual := _manual
	_manual = false
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		if was_manual:
			emit_signal("failed", "Could not check for updates.")
		return
	var data := parse_version_json(body.get_string_from_utf8())
	if data.is_empty():
		if was_manual:
			emit_signal("failed", "Could not check for updates.")
		return
	if compare_versions(str(data["version"]), current_version) > 0:
		_latest = data
		emit_signal("update_found", str(data["version"]))
	elif was_manual:
		emit_signal("update_none")


## Returns 1 when a is newer, -1 when older, 0 when equal or not readable.
static func compare_versions(a: String, b: String) -> int:
	var pa := _parts(a)
	var pb := _parts(b)
	if pa.is_empty() or pb.is_empty():
		return 0
	var count := maxi(pa.size(), pb.size())
	for i in count:
		var x: int = pa[i] if i < pa.size() else 0
		var y: int = pb[i] if i < pb.size() else 0
		if x > y:
			return 1
		if x < y:
			return -1
	return 0


## Reads version.json. Returns {} for a broken or unusable file, so a bad
## file never starts an update.
static func parse_version_json(text: String) -> Dictionary:
	var json := JSON.new()
	if json.parse(text) != OK or not (json.data is Dictionary):
		return {}
	var data: Dictionary = json.data
	var version := str(data.get("version", "")).strip_edges()
	var file := str(data.get("file", "")).strip_edges()
	var size := int(data.get("size", 0))
	if _parts(version).is_empty() or file.is_empty():
		return {}
	if file.contains("/") or file.contains("\\") or file.contains(".."):
		return {}
	if version.begins_with("v") or version.begins_with("V"):
		version = version.substr(1)
	return {"version": version, "file": file, "size": size}


## Downloads the new exe, writes the swap script and restarts the game.
func start_update() -> void:
	if _latest.is_empty():
		return
	if OS.has_feature("editor") or OS.get_name() != "Windows":
		emit_signal("failed", "Updates only work in the Windows build.")
		return
	var old_exe := OS.get_executable_path()
	var dir := "user://update"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var new_exe := ProjectSettings.globalize_path(dir.path_join(str(_latest["file"])))
	if FileAccess.file_exists(new_exe):
		DirAccess.remove_absolute(new_exe)

	_download = HTTPRequest.new()
	_download.timeout = 0.0
	_download.download_file = new_exe
	_download.download_chunk_size = 131072
	_download.request_completed.connect(_on_download_done.bind(old_exe, new_exe))
	add_child(_download)
	_last_got = -1
	emit_signal("progress", 0, int(_latest.get("size", 0)))
	if _download.request(ASSET_BASE + str(_latest["file"])) != OK:
		_download.queue_free()
		_download = null
		emit_signal("failed", "Could not start the download.")


func _process(_delta: float) -> void:
	if _download == null:
		return
	var got := _download.get_downloaded_bytes()
	if got == _last_got:
		return
	_last_got = got
	emit_signal("progress", got, _download.get_body_size())


func _on_download_done(result: int, code: int, _headers: PackedStringArray, _body: PackedByteArray, old_exe: String, new_exe: String) -> void:
	_download = null
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		_remove(new_exe)
		emit_signal("failed", "Update failed. The old game still works.")
		return
	var wanted := int(_latest.get("size", 0))
	var got := 0
	var file := FileAccess.open(new_exe, FileAccess.READ)
	if file != null:
		got = int(file.get_length())
		file.close()
	if wanted > 0 and got != wanted:
		_remove(new_exe)
		emit_signal("failed", "Update failed. The old game still works.")
		return
	var cmd := ProjectSettings.globalize_path("user://update/apply_update.cmd")
	if not _write_cmd(cmd, new_exe, old_exe):
		_remove(new_exe)
		emit_signal("failed", "Update failed. The old game still works.")
		return
	if OS.create_process("cmd.exe", ["/c", cmd]) < 0:
		_remove(new_exe)
		emit_signal("failed", "Update failed. The old game still works.")
		return
	get_tree().quit()


func _write_cmd(path: String, new_exe: String, old_exe: String) -> bool:
	var name := old_exe.get_file()
	var lines := [
		"@echo off",
		":wait",
		"tasklist /FI \"IMAGENAME eq %s\" 2>nul | find /I \"%s\" >nul" % [name, name],
		"if not errorlevel 1 (",
		"  ping -n 2 127.0.0.1 >nul",
		"  goto wait",
		")",
		"copy /Y \"%s\" \"%s\" >nul" % [new_exe, old_exe],
		"start \"\" \"%s\"" % old_exe,
		"(goto) 2>nul & del \"%~f0\"",
	]
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string("\r\n".join(lines) + "\r\n")
	file.close()
	return true


func _remove(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


static func _parts(version: String) -> PackedInt32Array:
	var out := PackedInt32Array()
	var text := version.strip_edges()
	if text.begins_with("v") or text.begins_with("V"):
		text = text.substr(1)
	if text.is_empty():
		return out
	for piece in text.split("."):
		if piece.is_empty() or not piece.is_valid_int():
			return PackedInt32Array()
		out.append(piece.to_int())
	return out
