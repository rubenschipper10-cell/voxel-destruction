class_name Updater
extends Node

## Silent update check and self-update for the Windows build.
##
## The game reads version.json from the latest GitHub release. If the new
## version is higher, it downloads the new exe and starts a small .cmd helper.
## The helper waits for this exact process, copies the new exe next to the old
## one, checks its size and then swaps the two files. It writes a log, so a
## failed swap is shown on the next start and does not look like a finished
## update. Every network step is async and every failure is quiet: the game
## stays playable offline.

signal update_found(version: String)
signal update_none
signal progress(received: int, total: int)
signal failed(message: String)

const VERSION_URL := "https://github.com/rubenschipper10-cell/voxel-destruction/releases/latest/download/version.json"
const ASSET_BASE := "https://github.com/rubenschipper10-cell/voxel-destruction/releases/latest/download/"
const UPDATE_DIR := "user://update"
const PENDING_PATH := "user://update/pending.json"
const LOG_PATH := "user://update/update.log"
const CMD_PATH := "user://update/apply_update.cmd"
const BACKUP_SUFFIX := ".old"
const STAGE_NAME := "VoxelDestruction-update.new.exe"
const WAIT_HELPER := 5.0

## The helper is ASCII only. cmd reads a batch file in the console code page,
## so a path with accents inside the file could break. Every path arrives as
## an argument from Godot instead, which keeps it in Unicode.
const HELPER := [
	"@echo off",
	"setlocal EnableExtensions",
	"rem Voxel Destruction update helper. ASCII only.",
	"rem 1 = downloaded exe, 2 = game exe, 3 = game PID, 4 = log, 5 = size",
	"set \"NEW=%~1\"",
	"set \"OLD=%~2\"",
	"set \"PID=%~3\"",
	"set \"LOG=%~4\"",
	"set \"WANT=%~5\"",
	"set \"STAGE=%~dp2" + STAGE_NAME + "\"",
	"set \"BACKUP=%OLD%" + BACKUP_SUFFIX + "\"",
	"call :note started",
	"",
	"if \"%NEW%\"==\"\" goto fail",
	"if \"%OLD%\"==\"\" goto fail",
	"if not exist \"%NEW%\" goto fail",
	"",
	"rem 1. Wait for the game to close. The PID is exact, so a second open",
	"rem    copy does not hold the update here.",
	"if \"%PID%\"==\"\" goto stage",
	"set \"TRIES=0\"",
	":wait",
	"tasklist /FI \"PID eq %PID%\" 2>nul | find /I \"%PID%\" >nul",
	"if errorlevel 1 goto stage",
	"set /a TRIES+=1",
	"if %TRIES% GEQ 120 goto timeout",
	"ping -n 2 127.0.0.1 >nul",
	"goto wait",
	":timeout",
	"call :note game did not close",
	"(goto) 2>nul & del \"%~f0\"",
	"",
	"rem 2. Copy the new exe next to the old one first. The old file is never",
	"rem    half written, so a failure can always start it again.",
	":stage",
	"set \"TRIES=0\"",
	":stage_copy",
	"copy /Y \"%NEW%\" \"%STAGE%\" >nul 2>&1",
	"if not errorlevel 1 goto check",
	"set /a TRIES+=1",
	"if %TRIES% GEQ 10 goto fail",
	"ping -n 2 127.0.0.1 >nul",
	"goto stage_copy",
	"",
	":check",
	"for %%A in (\"%STAGE%\") do set \"GOT=%%~zA\"",
	"if \"%WANT%\"==\"\" goto swap",
	"if \"%GOT%\"==\"%WANT%\" goto swap",
	"call :note size mismatch",
	"goto fail",
	"",
	"rem 3. Replace the old exe. The direct move works once the game has",
	"rem    closed. If Windows still blocks it, move the old file aside first",
	"rem    and put it back if the new file cannot take its place.",
	":swap",
	"move /Y \"%STAGE%\" \"%OLD%\" >nul 2>&1",
	"if not errorlevel 1 goto started",
	"del /Q \"%BACKUP%\" >nul 2>&1",
	"move /Y \"%OLD%\" \"%BACKUP%\" >nul 2>&1",
	"if errorlevel 1 goto fail",
	"move /Y \"%STAGE%\" \"%OLD%\" >nul 2>&1",
	"if errorlevel 1 goto restore",
	":started",
	"call :note swapped ok",
	"start \"\" \"%OLD%\"",
	"(goto) 2>nul & del \"%~f0\"",
	"",
	":restore",
	"move /Y \"%BACKUP%\" \"%OLD%\" >nul 2>&1",
	"",
	":fail",
	"call :note update failed, starting the old game",
	"if exist \"%STAGE%\" del /Q \"%STAGE%\" >nul 2>&1",
	"if exist \"%OLD%\" start \"\" \"%OLD%\"",
	"if not exist \"%OLD%\" if exist \"%BACKUP%\" start \"\" \"%BACKUP%\"",
	"(goto) 2>nul & del \"%~f0\"",
	"",
	":note",
	">>\"%LOG%\" echo [%date% %time%] %*",
	"exit /b 0",
]

static var current_version := ""

var _http: HTTPRequest
var _download: HTTPRequest
var _latest := {}
var _checking := false
var _manual := false
var _last_got := -1
var _update_error := ""


func _ready() -> void:
	add_to_group("updater")
	# The check and the download must keep going while the Esc panel is open.
	process_mode = Node.PROCESS_MODE_ALWAYS
	current_version = running_version()
	if OS.get_name() == "Windows" and not OS.has_feature("editor"):
		_check_last_update()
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


## Downloads the new exe, starts the swap helper and quits.
func start_update() -> void:
	if _latest.is_empty():
		return
	if OS.has_feature("editor") or OS.get_name() != "Windows":
		emit_signal("failed", "Updates only work in the Windows build.")
		return
	var old_exe := OS.get_executable_path()
	var dir := ProjectSettings.globalize_path(UPDATE_DIR)
	DirAccess.make_dir_recursive_absolute(dir)
	var new_exe := ProjectSettings.globalize_path(UPDATE_DIR.path_join(str(_latest["file"])))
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
	var version := str(_latest.get("version", ""))
	if not _write_pending(version, str(_latest["file"]), wanted):
		_remove(new_exe)
		emit_signal("failed", "Update failed. The old game still works.")
		return
	var log_path := ProjectSettings.globalize_path(LOG_PATH)
	_remove(LOG_PATH)
	if not _write_cmd(ProjectSettings.globalize_path(CMD_PATH)):
		_remove(PENDING_PATH)
		_remove(new_exe)
		emit_signal("failed", "Update failed. The old game still works.")
		return
	# "call" keeps cmd from stripping the quotes around the script path, and
	# every path is an argument, so the script itself stays ASCII.
	var args := [
		"/c", "call",
		_native(ProjectSettings.globalize_path(CMD_PATH)),
		_native(new_exe),
		_native(old_exe),
		str(OS.get_process_id()),
		_native(log_path),
		str(wanted) if wanted > 0 else "",
	]
	if OS.create_process("cmd.exe", args) < 0:
		_remove(PENDING_PATH)
		_remove(CMD_PATH)
		_remove(new_exe)
		emit_signal("failed", "Update failed. The old game still works.")
		return
	await _wait_for_helper()


## Waits a moment for the helper's first log line. Only then the game quits,
## so a helper that cannot start never leaves the player without a game.
func _wait_for_helper() -> void:
	var waited := 0.0
	while waited < WAIT_HELPER:
		await get_tree().create_timer(0.1).timeout
		waited += 0.1
		if FileAccess.file_exists(LOG_PATH):
			get_tree().quit()
			return
	_remove(PENDING_PATH)
	_remove(CMD_PATH)
	emit_signal("failed", "The update could not start. The old game still works.")


func _write_cmd(path: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string("\r\n".join(PackedStringArray(HELPER)) + "\r\n")
	file.close()
	return true


func _write_pending(version: String, file_name: String, size: int) -> bool:
	var file := FileAccess.open(PENDING_PATH, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify({
		"version": version,
		"file": file_name,
		"size": size,
	}))
	file.close()
	return true


## Reads the marker and the log from the last update. The new version running
## means the swap worked. Still the old version means it failed, and the
## reason is kept for the Esc panel and the first seconds on screen.
func _check_last_update() -> void:
	var pending := _read_json(PENDING_PATH)
	if pending.is_empty():
		_remove_stale()
		return
	var version := str(pending.get("version", "")).strip_edges()
	var file_name := str(pending.get("file", "")).strip_edges()
	_remove(PENDING_PATH)
	if version.is_empty() or compare_versions(running_version(), version) >= 0:
		_remove_leftovers(file_name)
		return
	var reason := _reason_from_log()
	_update_error = "Update to v%s did not finish." % version
	if not reason.is_empty():
		_update_error += " " + reason
	_update_error += " Download the game file again from GitHub."


## Called by the game after the HUD is ready, so a failed swap is not silent.
func report_last_result() -> void:
	if _update_error.is_empty():
		return
	var message := _update_error
	_update_error = ""
	emit_signal("failed", message)


## Old downloads, helpers and backups are only useful while an update is
## pending. A finished or failed update leaves them behind; a start without a
## marker is the proof that there is nothing to finish.
func _remove_stale() -> void:
	_remove_update_files("")


func _remove_leftovers(file_name: String) -> void:
	_remove_update_files(file_name)


## Removes the helper, the log, the backup and the staged copy. A valid
## download is only removed when the caller knows it is no longer needed.
func _remove_update_files(file_name: String) -> void:
	if not file_name.is_empty() and not file_name.contains("/") and not file_name.contains("\\"):
		_remove(UPDATE_DIR.path_join(file_name))
	_remove(LOG_PATH)
	_remove(CMD_PATH)
	var exe := OS.get_executable_path()
	_remove(exe + BACKUP_SUFFIX)
	_remove(exe.get_base_dir().path_join(STAGE_NAME))


func _last_log_line() -> String:
	var file := FileAccess.open(LOG_PATH, FileAccess.READ)
	if file == null:
		return ""
	var text := file.get_as_text()
	file.close()
	var lines := text.strip_edges().split("\n", false)
	if lines.is_empty():
		return ""
	var line := lines[lines.size() - 1].strip_edges()
	var close := line.find("]")
	if line.begins_with("[") and close > 0:
		line = line.substr(close + 1).strip_edges()
	return line.left(120)


func _reason_from_log() -> String:
	var line := _last_log_line()
	if line.contains("did not close"):
		return "The game did not close."
	if line.contains("size mismatch"):
		return "The download was not complete."
	if line.contains("copy") or line.contains("update failed"):
		return "The game file could not be replaced."
	return ""


func _read_json(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var text := file.get_as_text()
	file.close()
	var json := JSON.new()
	if json.parse(text) != OK or not (json.data is Dictionary):
		return {}
	return json.data


## cmd expects native backslashes; Godot returns a mix of both.
static func _native(path: String) -> String:
	return path.replace("/", "\\")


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
