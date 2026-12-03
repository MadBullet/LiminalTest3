class_name HUD
extends Control
## Minimal diegetic-leaning HUD: dot, zone title, captions, voice state, pause.

signal resume_requested
signal disconnect_requested
signal quit_requested

var _zone_label: Label
var _zone_sub: Label
var _zone_timer := 0.0
var _status: Label
var _voice: Label
var _captions: VBoxContainer
var _debug: Label
var _fade: ColorRect
var _pause: PanelContainer
var _crosshair: ColorRect
var _local_speaking := 0.0
var _remote_speaking: Dictionary = {}


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crosshair = ColorRect.new()
	_crosshair.color = Color(0.85, 0.88, 0.84, 0.55)
	_crosshair.size = Vector2(2, 2)
	_crosshair.set_anchors_preset(Control.PRESET_CENTER)
	_crosshair.position = Vector2(-1, -1)
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_crosshair)

	_zone_label = Label.new()
	_zone_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_zone_label.position = Vector2(-450, 110)
	_zone_label.size = Vector2(900, 48)
	_zone_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_zone_label.add_theme_font_size_override("font_size", 32)
	_zone_label.add_theme_color_override("font_color", Color(0.82, 0.84, 0.8))
	_zone_label.modulate.a = 0.0
	add_child(_zone_label)
	_zone_sub = Label.new()
	_zone_sub.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_zone_sub.position = Vector2(-450, 156)
	_zone_sub.size = Vector2(900, 30)
	_zone_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_zone_sub.add_theme_font_size_override("font_size", 16)
	_zone_sub.add_theme_color_override("font_color", Color(0.6, 0.63, 0.6))
	_zone_sub.modulate.a = 0.0
	add_child(_zone_sub)

	_status = Label.new()
	_status.position = Vector2(18, 16)
	_status.add_theme_font_size_override("font_size", 13)
	_status.add_theme_color_override("font_color", Color(0.65, 0.7, 0.67))
	add_child(_status)

	_voice = Label.new()
	_voice.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_voice.position = Vector2(-330, -46)
	_voice.size = Vector2(310, 28)
	_voice.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_voice.add_theme_font_size_override("font_size", 15)
	_voice.add_theme_color_override("font_color", Color(0.5, 0.9, 0.64))
	add_child(_voice)

	_captions = VBoxContainer.new()
	_captions.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_captions.position = Vector2(0, -150)
	_captions.size = Vector2(0, 100)
	_captions.alignment = BoxContainer.ALIGNMENT_END
	_captions.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_captions)

	_debug = Label.new()
	_debug.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_debug.position = Vector2(-500, 16)
	_debug.size = Vector2(480, 200)
	_debug.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_debug.add_theme_font_size_override("font_size", 12)
	_debug.add_theme_color_override("font_color", Color(0.6, 0.75, 0.66))
	_debug.visible = false
	add_child(_debug)

	_fade = ColorRect.new()
	_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fade.color = Color(0.005, 0.007, 0.008, 0.0)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_fade)

	_pause = _build_pause()
	_pause.visible = false
	add_child(_pause)
	Game.caption.connect(_on_caption)
	visible = false


func _build_pause() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(360, 310)
	panel.position = Vector2(-180, -155)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.025, 0.03, 0.032, 0.96)
	style.border_color = Color(0.28, 0.33, 0.3)
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.set_content_margin_all(24)
	panel.add_theme_stylebox_override("panel", style)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	panel.add_child(vb)
	var title := Label.new()
	title.text = "ПАУЗА"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 24)
	vb.add_child(title)
	var resume := Button.new()
	resume.text = "Продолжить"
	resume.pressed.connect(func(): resume_requested.emit())
	vb.add_child(resume)
	var disconnect := Button.new()
	disconnect.text = "Покинуть мир"
	disconnect.pressed.connect(func(): disconnect_requested.emit())
	vb.add_child(disconnect)
	var quit := Button.new()
	quit.text = "Выйти из игры"
	quit.pressed.connect(func(): quit_requested.emit())
	vb.add_child(quit)
	var hint := Label.new()
	hint.text = "Esc — вернуться в игру\nV — рация (если включён PTT)"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", Color(0.55, 0.6, 0.57))
	vb.add_child(hint)
	return panel


func _process(delta: float) -> void:
	_zone_timer -= delta
	var target_alpha := clampf(_zone_timer / 1.5, 0.0, 1.0) if _zone_timer > 0.0 else 0.0
	_zone_label.modulate.a = target_alpha
	_zone_sub.modulate.a = target_alpha
	_local_speaking = maxf(0.0, _local_speaking - delta * 1.6)
	var lines: Array[String] = []
	if _local_speaking > 0.03:
		lines.append("ВЫ")
	for id in _remote_speaking:
		_remote_speaking[id] = maxf(0.0, float(_remote_speaking[id]) - delta * 1.6)
		if _remote_speaking[id] > 0.03:
			lines.append(str(Net.player_names.get(id, "Reader")))
	_voice.text = "◉  " + "  ·  ".join(lines) if not lines.is_empty() else ""


func show_zone(title: String, subtitle: String) -> void:
	_zone_label.text = title.to_upper()
	_zone_sub.text = subtitle
	_zone_timer = 6.0


func set_status(text: String) -> void:
	_status.text = text


func set_local_speaking(level: float) -> void:
	_local_speaking = maxf(_local_speaking, level)


func set_remote_speaking(id: int, level: float) -> void:
	_remote_speaking[id] = maxf(float(_remote_speaking.get(id, 0.0)), level)


func set_debug(text: String, show: bool) -> void:
	_debug.text = text
	_debug.visible = show


func show_pause(show: bool) -> void:
	_pause.visible = show
	_crosshair.visible = not show


func fade_out_in() -> void:
	var tween := create_tween()
	tween.tween_property(_fade, "color:a", 0.94, 0.45)
	tween.tween_interval(0.35)
	tween.tween_property(_fade, "color:a", 0.0, 1.2)


func _on_caption(text: String, _at: Vector3) -> void:
	var label := Label.new()
	label.text = "[" + text + "]"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 15)
	label.add_theme_color_override("font_color", Color(0.66, 0.69, 0.65))
	_captions.add_child(label)
	while _captions.get_child_count() > 3:
		var old := _captions.get_child(0)
		_captions.remove_child(old)
		old.queue_free()
	var tween := create_tween()
	tween.tween_interval(4.5)
	tween.tween_property(label, "modulate:a", 0.0, 1.2)
	tween.tween_callback(label.queue_free)


func clear_voice_peer(id: int) -> void:
	_remote_speaking.erase(id)