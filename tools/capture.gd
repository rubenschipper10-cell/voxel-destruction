extends SceneTree

## Tries to save one screenshot of the running scene. On a machine without a
## GPU or a display this reports that no image is available.

var _main: Node
var _t := 0.0
var _done := false


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	current_scene = _main
	print("CAPTURE: display=%s renderer=%s" % [
		DisplayServer.get_name(),
		RenderingServer.get_video_adapter_name(),
	])


func _process(delta: float) -> bool:
	_t += delta
	if _done or _t < 0.8:
		return false
	_done = true
	var texture := root.get_texture()
	if texture == null:
		print("CAPTURE: FAIL no viewport texture")
		quit(0)
		return false
	var image := texture.get_image()
	if image == null or image.is_empty():
		print("CAPTURE: FAIL no image: the headless renderer has no GPU path here")
		quit(0)
		return false
	var path := "res://build/screenshot.png"
	var err := image.save_png(path)
	print("CAPTURE: OK %dx%d -> %s (%d)" % [image.get_width(), image.get_height(), path, err])
	quit(0)
	return false
