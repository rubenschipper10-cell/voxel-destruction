class_name PostFX
extends CanvasLayer

## Draws the film grade (vignette and grain) over the world, under the HUD, and
## the white hot edge of a close blast.

const SHADER := preload("res://shaders/post_fx.gdshader")

static var instance

var _flash: TextureRect
var _white: ColorRect
var _tween: Tween


func _ready() -> void:
	layer = 1
	instance = self
	var rect := ColorRect.new()
	rect.name = "Grade"
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var material := ShaderMaterial.new()
	material.shader = SHADER
	rect.material = material
	add_child(rect)

	_flash = TextureRect.new()
	_flash.name = "BlastFlash"
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash.texture = _edge_texture()
	_flash.stretch_mode = TextureRect.STRETCH_SCALE
	_flash.modulate = Color(1.0, 0.96, 0.90, 0.0)
	_flash.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	add_child(_flash)

	_white = ColorRect.new()
	_white.name = "BlastWhite"
	_white.set_anchors_preset(Control.PRESET_FULL_RECT)
	_white.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_white.color = Color(1.0, 0.97, 0.92, 0.0)
	add_child(_white)


## A short white edge on the screen. strength 0..1, falls off with distance.
static func screen_flash(strength: float) -> void:
	if instance == null or not is_instance_valid(instance):
		return
	instance._flash_now(clampf(strength, 0.0, 1.0))


func _flash_now(strength: float) -> void:
	if strength <= 0.01:
		return
	if _tween != null and _tween.is_valid():
		_tween.kill()
	# Dim on purpose: the edge flash shows the blast without washing the view.
	_flash.modulate = Color(1.0, 0.96, 0.90, strength * 0.28)
	_white.color = Color(1.0, 0.97, 0.92, strength * strength * 0.07)
	_tween = create_tween()
	_tween.set_parallel(true)
	_tween.tween_property(_flash, "modulate:a", 0.0, 0.42)
	_tween.tween_property(_white, "color:a", 0.0, 0.16)


func _edge_texture() -> Texture2D:
	var gradient := Gradient.new()
	gradient.set_color(0, Color(1.0, 1.0, 1.0, 0.0))
	gradient.set_color(0.55, Color(1.0, 1.0, 1.0, 0.10))
	gradient.set_color(0.85, Color(1.0, 1.0, 1.0, 0.75))
	gradient.set_color(1, Color(1.0, 1.0, 1.0, 1.0))
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(0.5, 0.0)
	texture.width = 256
	texture.height = 256
	return texture
