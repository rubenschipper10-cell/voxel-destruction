class_name HUD
extends CanvasLayer

## Crosshair, FPS, destroyed cells, the pause overlay and the weapon corner:
## the full weapon list with key and ammo, the active name, the cooldown bar,
## and the graphics panel with the SHAKE slider.

const CD_WIDTH := 296.0
const CARD_BG := Color(0.06, 0.07, 0.09, 0.72)
const SLOT_BG := Color(0.10, 0.12, 0.15, 0.70)
const SLOT_BG_ON := Color(0.85, 0.50, 0.16, 0.92)
const TEXT_DIM := Color(0.78, 0.81, 0.87, 0.95)
const TEXT_ON := Color(0.10, 0.08, 0.05, 1.0)
## Burning cells at which the fire warning line appears.
const FIRE_WARN_COUNT := 20

signal check_updates_pressed
signal update_pressed
signal reset_pressed

var _fps_label: Label
var _destroyed_label: Label
var _pause_root: Control
var _destroyed := 0
var _refresh := 0.0

var _card: Control
var _card_name: Label
var _card_key: Label
var _card_info: Label
var _cd_bg: ColorRect
var _cd_fill: ColorRect
var _chips: Control
var _slots: Array[ColorRect] = []
var _slot_labels: Array[Label] = []
var _slot_keys: Array[String] = []
var _slot_shorts: Array[String] = []
var _ammo_text: Array = []
var _shake_value: Label
var _slow_value: Label
var _slow_label: Label
var _fire_label: Label
var _preset_option: OptionButton
var _reflections_toggle: CheckButton
var _window_option: OptionButton
var _resolution_option: OptionButton
var _update_line: Label
var _update_button: Button
var _update_status: Label
var _check_button: Button
var _goal_pct: Label
var _goal_fuel: Label
var _note: Label
var _fly_label: Label
var _note_left := 0.0


func _ready() -> void:
	add_to_group("hud")
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()


func set_destroyed(value: int) -> void:
	_destroyed = value
	if _destroyed_label != null:
		_destroyed_label.text = "Destroyed cells: %d" % _destroyed


func set_paused(value: bool) -> void:
	if _reflections_toggle != null:
		_reflections_toggle.set_pressed_no_signal(GameSettings.reflections)
	if _pause_root != null:
		_pause_root.visible = value


func set_flying(value: bool) -> void:
	if _fly_label != null:
		_fly_label.visible = value


## Small line at the top that shows slow motion is on and its set speed.
func set_slow_motion(active: bool, factor: float) -> void:
	if _slow_label == null:
		return
	_slow_label.visible = active
	_slow_label.text = "SLOW MOTION  %.2fx" % clampf(factor, 0.1, 0.9)


## Warning line at the top when the fire grows large. pending is accepted for
## callers that want to add it later; the shown count is burning cells.
func set_fire(burning: int, _pending: int = 0) -> void:
	if _fire_label == null:
		return
	var active := burning >= FIRE_WARN_COUNT
	_fire_label.visible = active
	if active:
		_fire_label.text = "FIRE SPREADING  %d cells" % burning


## Builds the weapon chips: key, short name and ammo. Safe to call twice.
func setup_weapons(entries: Array) -> void:
	if _chips == null or not _slots.is_empty():
		return
	for i in entries.size():
		var bg := ColorRect.new()
		bg.position = Vector2(i * 81.0, 0.0)
		bg.size = Vector2(77.0, 30.0)
		bg.color = SLOT_BG
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_chips.add_child(bg)
		_slots.append(bg)

		var label := _make_label("%s  %s" % [entries[i]["key"], entries[i]["short"]], 13)
		label.position = Vector2(i * 81.0, 7.0)
		label.size = Vector2(77.0, 20.0)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.add_theme_color_override("font_color", TEXT_DIM)
		_chips.add_child(label)
		_slot_labels.append(label)
		_slot_keys.append(str(entries[i]["key"]))
		_slot_shorts.append(str(entries[i]["short"]))
	for i in _slots.size():
		_slot_labels[i].text = _slot_text(i)


## Ammo per slot, as short text: "4 / 6", "1 / 3", "-". Updated by weapons.
func set_ammo_list(ammo: Array) -> void:
	_ammo_text = ammo
	for i in _slot_labels.size():
		_slot_labels[i].text = _slot_text(i)


func _slot_text(index: int) -> String:
	if index < 0 or index >= _slot_keys.size():
		return ""
	var ammo := ""
	if index < _ammo_text.size():
		ammo = str(_ammo_text[index])
	if ammo.is_empty() or ammo == "-":
		return "%s %s" % [_slot_keys[index], _slot_shorts[index]]
	return "%s %s %s" % [_slot_keys[index], _slot_shorts[index], ammo.replace(" ", "")]


func set_weapon(index: int, weapon_name: String, key: String, info: String) -> void:
	if _card_name == null:
		return
	_card_name.text = weapon_name
	_card_key.text = "Key %s" % key
	_card_info.text = info
	for i in _slots.size():
		var on := i == index
		_slots[i].color = SLOT_BG_ON if on else SLOT_BG
		_slot_labels[i].add_theme_color_override("font_color", TEXT_ON if on else TEXT_DIM)


## 1.0 = just used, 0.0 = ready.
func set_cooldown(value: float) -> void:
	if _cd_fill == null:
		return
	var cd := clampf(value, 0.0, 1.0)
	_cd_fill.size = Vector2(CD_WIDTH * cd, 9.0)
	_cd_fill.color = Color(0.95, 0.55, 0.16, 0.95) if cd > 0.0 else Color(0.32, 0.68, 0.38, 0.9)
	if _card_key != null:
		_card_key.add_theme_color_override("font_color", TEXT_DIM if cd > 0.0 else Color(0.55, 0.92, 0.62, 1.0))


func _process(delta: float) -> void:
	if _note_left > 0.0:
		_note_left -= delta
		if _note_left <= 0.0 and _note != null:
			_note.visible = false
	_refresh += delta
	if _refresh >= 0.25:
		_refresh = 0.0
		if _fps_label != null:
			_fps_label.text = "FPS: %d" % Engine.get_frames_per_second()


func _build() -> void:
	var root := Control.new()
	root.name = "Root"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_build_crosshair(root)

	_fps_label = _make_label("FPS: 0", 18)
	_fps_label.position = Vector2(22.0, 16.0)
	root.add_child(_fps_label)

	_destroyed_label = _make_label("Destroyed cells: 0", 18)
	_destroyed_label.position = Vector2(22.0, 44.0)
	root.add_child(_destroyed_label)

	var hint := _make_label("WASD move   Shift sprint   Space jump   V fly   1-9 weapon   Click fire   G detonate   F reload   Q slow motion   R reset   Esc pause", 15)
	hint.name = "ControlsHint"
	hint.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	hint.position = Vector2(-480.0, -46.0)
	hint.size = Vector2(960.0, 24.0)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.modulate = Color(1.0, 1.0, 1.0, 0.65)
	root.add_child(hint)

	var version := _make_label("v%s" % str(ProjectSettings.get_setting("application/config/version", "0.0.0")), 14)
	version.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	version.position = Vector2(22.0, -38.0)
	version.size = Vector2(160.0, 22.0)
	version.modulate = Color(1.0, 1.0, 1.0, 0.55)
	root.add_child(version)

	_fly_label = _make_label("FLY MODE   Space up   Ctrl down   V land", 18)
	_fly_label.name = "FlyMode"
	_fly_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_fly_label.position = Vector2(-360.0, 84.0)
	_fly_label.size = Vector2(720.0, 28.0)
	_fly_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_fly_label.add_theme_color_override("font_color", Color(0.55, 0.85, 1.0, 0.95))
	_fly_label.visible = false
	root.add_child(_fly_label)

	_slow_label = _make_label("SLOW MOTION  0.25x", 17)
	_slow_label.name = "SlowMotion"
	_slow_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_slow_label.position = Vector2(-220.0, 116.0)
	_slow_label.size = Vector2(440.0, 26.0)
	_slow_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_slow_label.add_theme_color_override("font_color", Color(0.62, 0.84, 1.0, 0.96))
	_slow_label.visible = false
	root.add_child(_slow_label)

	_fire_label = _make_label("FIRE SPREADING  0 cells", 17)
	_fire_label.name = "FireWarning"
	_fire_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_fire_label.position = Vector2(-220.0, 148.0)
	_fire_label.size = Vector2(440.0, 26.0)
	_fire_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_fire_label.add_theme_color_override("font_color", Color(1.0, 0.58, 0.26, 0.97))
	_fire_label.visible = false
	root.add_child(_fire_label)

	_note = _make_label("", 18)
	_note.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_note.position = Vector2(-470.0, 20.0)
	_note.size = Vector2(940.0, 54.0)
	_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note.add_theme_color_override("font_color", Color(1.0, 0.78, 0.42, 1.0))
	_note.visible = false
	root.add_child(_note)

	_build_goal(root)
	_build_weapon_ui(root)
	_build_pause(root)


func _build_weapon_ui(root: Control) -> void:
	_chips = Control.new()
	_chips.name = "Slots"
	_chips.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_chips.position = Vector2(-752.0, -96.0)
	_chips.size = Vector2(728.0, 32.0)
	_chips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_chips)

	var new_keys := _make_label("1 hammer  2 rocket  3 C4  4 nuke  5 sonic  6 cluster  7 grenade  8 singularity  9 tunnel", 12)
	new_keys.name = "NewKeys"
	new_keys.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	# Above the weapon card: at y -124 the card covered the end of the line.
	new_keys.position = Vector2(-752.0, -232.0)
	new_keys.size = Vector2(728.0, 20.0)
	new_keys.add_theme_color_override("font_color", Color(0.95, 0.78, 0.52, 0.92))
	root.add_child(new_keys)

	_card = Control.new()
	_card.name = "WeaponCard"
	_card.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_card.position = Vector2(-352.0, -202.0)
	_card.size = Vector2(332.0, 104.0)
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_card)

	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = CARD_BG
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.add_child(bg)

	var stripe := ColorRect.new()
	stripe.position = Vector2(0.0, 0.0)
	stripe.size = Vector2(4.0, 104.0)
	stripe.color = Color(0.95, 0.55, 0.16, 0.95)
	stripe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.add_child(stripe)

	_card_name = _make_label("", 21)
	_card_name.position = Vector2(16.0, 8.0)
	_card_name.size = Vector2(240.0, 30.0)
	_card.add_child(_card_name)

	_card_key = _make_label("", 14)
	_card_key.position = Vector2(244.0, 14.0)
	_card_key.size = Vector2(74.0, 22.0)
	_card_key.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_card.add_child(_card_key)

	_card_info = _make_label("", 15)
	_card_info.position = Vector2(16.0, 42.0)
	_card_info.size = Vector2(302.0, 22.0)
	_card_info.add_theme_color_override("font_color", TEXT_DIM)
	_card.add_child(_card_info)

	_cd_bg = ColorRect.new()
	_cd_bg.position = Vector2(16.0, 78.0)
	_cd_bg.size = Vector2(CD_WIDTH, 9.0)
	_cd_bg.color = Color(0.0, 0.0, 0.0, 0.45)
	_cd_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.add_child(_cd_bg)

	_cd_fill = ColorRect.new()
	_cd_fill.position = Vector2(16.0, 78.0)
	_cd_fill.size = Vector2(0.0, 9.0)
	_cd_fill.color = Color(0.95, 0.55, 0.16, 0.95)
	_cd_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.add_child(_cd_fill)


func _build_pause(root: Control) -> void:
	_pause_root = Control.new()
	_pause_root.name = "Pause"
	_pause_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pause_root.visible = false
	root.add_child(_pause_root)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.02, 0.03, 0.05, 0.6)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pause_root.add_child(dim)

	var title := _make_label("PAUSED", 52)
	title.set_anchors_preset(Control.PRESET_CENTER)
	title.position = Vector2(-300.0, -90.0)
	title.size = Vector2(600.0, 70.0)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pause_root.add_child(title)

	var sub := _make_label("Press Esc or click to resume", 20)
	sub.set_anchors_preset(Control.PRESET_CENTER)
	sub.position = Vector2(-300.0, -20.0)
	sub.size = Vector2(600.0, 40.0)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pause_root.add_child(sub)

	_build_graphics_panel(_pause_root)
	_build_updates_panel(_pause_root)
	_build_reset_panel(_pause_root)


func _build_graphics_panel(parent: Control) -> void:
	GameSettings.ensure_loaded()
	var panel := Control.new()
	panel.name = "Graphics"
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.position = Vector2(-310.0, 28.0)
	panel.size = Vector2(620.0, 252.0)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	parent.add_child(panel)

	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.05, 0.06, 0.08, 0.86)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.add_child(bg)

	var title := _make_label("GRAPHICS", 20)
	title.position = Vector2(20.0, 12.0)
	panel.add_child(title)

	# Reflections switch: off removes screen-space reflections and sky
	# reflected light (the Android port starts with it off).
	_reflections_toggle = CheckButton.new()
	_reflections_toggle.name = "ReflectionsToggle"
	_reflections_toggle.text = "Reflections"
	_reflections_toggle.tooltip_text = "Screen-space reflections and sky light on wet road, glass and metal. Off saves GPU time."
	_reflections_toggle.position = Vector2(430.0, 6.0)
	_reflections_toggle.size = Vector2(174.0, 34.0)
	_reflections_toggle.add_theme_font_size_override("font_size", 15)
	_reflections_toggle.focus_mode = Control.FOCUS_NONE
	_reflections_toggle.button_pressed = GameSettings.reflections
	_reflections_toggle.toggled.connect(_on_reflections_toggled)
	panel.add_child(_reflections_toggle)

	_preset_option = _make_option(panel, "Preset", 40.0, GameSettings.PRESET_NAMES, GameSettings.preset)
	_preset_option.item_selected.connect(_on_preset_selected)

	_window_option = _make_option(panel, "Window mode", 76.0, ["Fullscreen", "Borderless", "Windowed"], GameSettings.window_mode)
	_window_option.item_selected.connect(_on_window_selected)

	var names: Array[String] = []
	for res in GameSettings.RESOLUTIONS:
		names.append("%d x %d" % [res.x, res.y])
	var index := GameSettings.RESOLUTIONS.find(GameSettings.resolution)
	if index < 0:
		index = 2
	_resolution_option = _make_option(panel, "Resolution", 112.0, names, index)
	_resolution_option.item_selected.connect(_on_resolution_selected)

	var shake_label := _make_label("Screen shake", 16)
	shake_label.position = Vector2(20.0, 154.0)
	shake_label.size = Vector2(180.0, 24.0)
	panel.add_child(shake_label)

	var slider := HSlider.new()
	slider.name = "ShakeSlider"
	slider.position = Vector2(200.0, 146.0)
	slider.size = Vector2(330.0, 32.0)
	slider.min_value = 0.0
	slider.max_value = 100.0
	slider.step = 1.0
	slider.value = float(GameSettings.shake)
	slider.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.add_child(slider)

	_shake_value = _make_label("%d%%" % GameSettings.shake, 16)
	_shake_value.position = Vector2(540.0, 154.0)
	_shake_value.size = Vector2(60.0, 24.0)
	_shake_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	panel.add_child(_shake_value)
	slider.value_changed.connect(_on_shake_changed)

	var slow_label := _make_label("Slow motion", 16)
	slow_label.position = Vector2(20.0, 192.0)
	slow_label.size = Vector2(180.0, 24.0)
	panel.add_child(slow_label)

	var slow_slider := HSlider.new()
	slow_slider.name = "SlowSlider"
	slow_slider.position = Vector2(200.0, 184.0)
	slow_slider.size = Vector2(330.0, 32.0)
	slow_slider.min_value = GameSettings.SLOW_MIN
	slow_slider.max_value = GameSettings.SLOW_MAX
	slow_slider.step = 0.05
	slow_slider.value = GameSettings.slow_motion
	slow_slider.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.add_child(slow_slider)

	_slow_value = _make_label("%.2fx" % GameSettings.slow_motion, 16)
	_slow_value.name = "SlowValue"
	_slow_value.position = Vector2(540.0, 192.0)
	_slow_value.size = Vector2(60.0, 24.0)
	_slow_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	panel.add_child(_slow_value)
	slow_slider.value_changed.connect(_on_slow_changed)

	var hint := _make_label("Saved automatically. Shake 0 = off. Hold Q to slow the world. Esc to resume.", 14)
	hint.position = Vector2(20.0, 222.0)
	hint.modulate = Color(1.0, 1.0, 1.0, 0.6)
	panel.add_child(hint)


## Small goal in the corner: how much of the city is gone, and the fuel tanks.
func _build_goal(root: Control) -> void:
	var panel := Control.new()
	panel.name = "Goal"
	panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	panel.position = Vector2(-272.0, 16.0)
	panel.size = Vector2(250.0, 96.0)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(panel)

	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = CARD_BG
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(bg)

	var title := _make_label("CITY DESTROYED", 12)
	title.position = Vector2(14.0, 8.0)
	title.add_theme_color_override("font_color", TEXT_DIM)
	panel.add_child(title)

	_goal_pct = _make_label("0%", 28)
	_goal_pct.position = Vector2(14.0, 22.0)
	_goal_pct.size = Vector2(220.0, 34.0)
	panel.add_child(_goal_pct)

	_goal_fuel = _make_label("Fuel tanks  0 / 0", 14)
	_goal_fuel.position = Vector2(14.0, 62.0)
	_goal_fuel.size = Vector2(230.0, 22.0)
	_goal_fuel.add_theme_color_override("font_color", TEXT_DIM)
	panel.add_child(_goal_fuel)


func set_goal(percent: float, fuel_done: int, fuel_total: int) -> void:
	if _goal_pct != null:
		_goal_pct.text = "%d%%" % int(round(percent))
	if _goal_fuel != null:
		_goal_fuel.text = "Fuel tanks  %d / %d" % [mini(fuel_done, fuel_total), fuel_total]
		var done_all := fuel_total > 0 and fuel_done >= fuel_total
		_goal_fuel.add_theme_color_override("font_color", Color(0.55, 0.92, 0.62, 1.0) if done_all else TEXT_DIM)


func _build_updates_panel(parent: Control) -> void:
	var panel := Control.new()
	panel.name = "Updates"
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.position = Vector2(-310.0, 292.0)
	panel.size = Vector2(620.0, 140.0)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	parent.add_child(panel)

	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.05, 0.06, 0.08, 0.86)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.add_child(bg)

	var title := _make_label("UPDATES", 20)
	title.position = Vector2(20.0, 12.0)
	panel.add_child(title)

	var version := _make_label("Version v%s" % str(ProjectSettings.get_setting("application/config/version", "0.0.0")), 16)
	version.position = Vector2(20.0, 46.0)
	version.size = Vector2(320.0, 24.0)
	version.add_theme_color_override("font_color", TEXT_DIM)
	panel.add_child(version)

	_check_button = Button.new()
	_check_button.text = "Check for updates"
	_check_button.position = Vector2(370.0, 40.0)
	_check_button.size = Vector2(230.0, 34.0)
	_check_button.add_theme_font_size_override("font_size", 16)
	_check_button.pressed.connect(func() -> void: check_updates_pressed.emit())
	panel.add_child(_check_button)

	_update_line = _make_label("", 16)
	_update_line.position = Vector2(20.0, 82.0)
	_update_line.size = Vector2(340.0, 24.0)
	_update_line.add_theme_color_override("font_color", Color(0.98, 0.78, 0.42, 1.0))
	_update_line.visible = false
	panel.add_child(_update_line)

	_update_button = Button.new()
	_update_button.text = "Update"
	_update_button.position = Vector2(370.0, 76.0)
	_update_button.size = Vector2(230.0, 34.0)
	_update_button.add_theme_font_size_override("font_size", 16)
	_update_button.visible = false
	_update_button.pressed.connect(func() -> void:
		update_pressed.emit()
		_update_button.disabled = true
	)
	panel.add_child(_update_button)

	_update_status = _make_label("", 14)
	_update_status.position = Vector2(20.0, 118.0)
	_update_status.size = Vector2(580.0, 22.0)
	_update_status.modulate = Color(1.0, 1.0, 1.0, 0.7)
	panel.add_child(_update_status)


## RESET MAP: a clear button in the pause panel and the R key. It puts every
## cell, prop and the goal back without reloading the scene.
func _build_reset_panel(parent: Control) -> void:
	var panel := Control.new()
	panel.name = "Reset"
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.position = Vector2(-310.0, 440.0)
	panel.size = Vector2(620.0, 84.0)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	parent.add_child(panel)

	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.05, 0.06, 0.08, 0.86)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.add_child(bg)

	var button := Button.new()
	button.name = "ResetButton"
	button.text = "RESET MAP"
	button.position = Vector2(20.0, 14.0)
	button.size = Vector2(200.0, 44.0)
	button.add_theme_font_size_override("font_size", 20)
	button.add_theme_color_override("font_color", Color(0.10, 0.08, 0.05, 1.0))
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.95, 0.62, 0.20, 0.95)
	normal.corner_radius_top_left = 3
	normal.corner_radius_top_right = 3
	normal.corner_radius_bottom_left = 3
	normal.corner_radius_bottom_right = 3
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(1.0, 0.72, 0.30, 1.0)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", hover)
	button.pressed.connect(func() -> void: reset_pressed.emit())
	panel.add_child(button)

	var note := _make_label("R key also works. Every cell and prop comes back, fire and debris go, the goal goes to 0.", 14)
	note.position = Vector2(238.0, 20.0)
	note.size = Vector2(370.0, 42.0)
	note.add_theme_color_override("font_color", TEXT_DIM)
	panel.add_child(note)


## The update line and the Update button appear only when a newer build exists.
func on_update_found(version: String) -> void:
	if _update_line == null:
		return
	_update_line.text = "Update ready: v%s" % version
	_update_line.visible = true
	_update_button.visible = true
	_update_button.disabled = false
	_update_status.text = ""


func on_update_none() -> void:
	if _update_status != null:
		_update_status.text = "You have the newest version."


func on_update_failed(message: String) -> void:
	if _update_status != null:
		_update_status.text = message
	if _update_button != null:
		_update_button.disabled = false
	show_note(message)


## A short line at the top of the screen, so a failed update is seen at once.
func show_note(text: String) -> void:
	if _note == null or text.is_empty():
		return
	_note.text = text
	_note.visible = true
	_note_left = 14.0


func on_update_progress(received: int, total: int) -> void:
	if _update_status == null:
		return
	if total <= 0:
		_update_status.text = "Downloading update..."
	else:
		_update_status.text = "Downloading update... %d%%" % int(100.0 * float(received) / float(total))


func _make_option(parent: Control, title: String, y: float, items: Array, selected: int) -> OptionButton:
	var label := _make_label(title, 16)
	label.position = Vector2(20.0, y + 6.0)
	label.size = Vector2(180.0, 24.0)
	parent.add_child(label)

	var option := OptionButton.new()
	option.position = Vector2(200.0, y)
	option.size = Vector2(400.0, 34.0)
	option.add_theme_font_size_override("font_size", 16)
	for item in items:
		option.add_item(str(item))
	option.selected = clampi(selected, 0, items.size() - 1)
	parent.add_child(option)
	return option


func _on_preset_selected(index: int) -> void:
	GameSettings.set_preset(index, get_tree())


func _on_reflections_toggled(on: bool) -> void:
	GameSettings.set_reflections(on, get_tree())


func _on_shake_changed(value: float) -> void:
	var amount := int(round(value))
	GameSettings.set_shake(amount)
	if _shake_value != null:
		_shake_value.text = "%d%%" % amount


func _on_slow_changed(value: float) -> void:
	var factor := clampf(snappedf(value, 0.05), GameSettings.SLOW_MIN, GameSettings.SLOW_MAX)
	GameSettings.set_slow_motion(factor)
	if _slow_value != null:
		_slow_value.text = "%.2fx" % factor


func _on_window_selected(index: int) -> void:
	GameSettings.set_window(index, GameSettings.resolution)


func _on_resolution_selected(index: int) -> void:
	if index < 0 or index >= GameSettings.RESOLUTIONS.size():
		return
	GameSettings.set_window(GameSettings.window_mode, GameSettings.RESOLUTIONS[index])


func _build_crosshair(root: Control) -> void:
	var cross := Control.new()
	cross.name = "Crosshair"
	cross.set_anchors_preset(Control.PRESET_CENTER)
	cross.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(cross)

	var color := Color(1.0, 1.0, 1.0, 0.85)
	_add_bar(cross, Rect2(-1.0, -12.0, 2.0, 7.0), color)
	_add_bar(cross, Rect2(-1.0, 5.0, 2.0, 7.0), color)
	_add_bar(cross, Rect2(-12.0, -1.0, 7.0, 2.0), color)
	_add_bar(cross, Rect2(5.0, -1.0, 7.0, 2.0), color)
	_add_bar(cross, Rect2(-1.0, -1.0, 2.0, 2.0), Color(1.0, 0.55, 0.2, 0.95))


func _add_bar(parent: Control, rect: Rect2, color: Color) -> void:
	var bar := ColorRect.new()
	bar.position = rect.position
	bar.size = rect.size
	bar.color = color
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(bar)


func _make_label(text: String, size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.95))
	label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.75))
	label.add_theme_constant_override("outline_size", 4)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label
