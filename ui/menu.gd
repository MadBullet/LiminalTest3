class_name MainMenu
extends Control
## Title screen, session setup and graphics/audio options.

signal solo_requested(seed: int)
signal host_requested(port: int, seed: int)
signal join_requested(ip: String, port: int)

var _name: LineEdit
var _seed: LineEdit
var _ip: LineEdit
var _port: LineEdit
var _status: Label
var _quality: OptionButton
var _sensitivity: HSlider
var _volume: HSlider
var _ptt: CheckBox
var _captions: CheckBox


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.012, 0.015, 0.017, 1.0)
	add_child(bg)
	var stripe := ColorRect.new()
	stripe.color = Color(0.16, 0.2, 0.19, 0.35)
	stripe.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	stripe.size = Vector2(4, 0)
	stripe.position.x = 54
	add_child(stripe)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 90)
	margin.add_theme_constant_override("margin_top", 64)
	margin.add_theme_constant_override("margin_right", 90)
	margin.add_theme_constant_override("margin_bottom", 60)
	add_child(margin)
	var root := HBoxContainer.new()
	root.add_theme_constant_override("separation", 70)
	margin.add_child(root)

	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(510, 0)
	left.add_theme_constant_override("separation", 10)
	root.add_child(left)
	var title := Label.new()
	title.text = "LIMINAL\nSTACKS"
	title.add_theme_font_size_override("font_size", 62)
	title.add_theme_color_override("font_color", Color(0.79, 0.83, 0.78))
	left.add_child(title)
	var subtitle := Label.new()
	subtitle.text = "Библиотека, которой нет на плане. Она продолжается дальше."
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	subtitle.add_theme_font_size_override("font_size", 16)
	subtitle.add_theme_color_override("font_color", Color(0.5, 0.55, 0.52))
	left.add_child(subtitle)
	left.add_child(_spacer(18))

	_name = _line("Имя читателя", Game.player_name)
	left.add_child(_labeled("ИМЯ", _name))
	_seed = _line("Пусто — случайный мир", "")
	left.add_child(_labeled("СЕКТОР / SEED", _seed))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_ip = _line("IP хоста (Porthole)", "127.0.0.1")
	_ip.size_flags_stretch_ratio = 2.0
	_port = _line("Порт", str(Game.DEFAULT_PORT))
	_port.custom_minimum_size = Vector2(110, 0)
	row.add_child(_ip)
	row.add_child(_port)
	left.add_child(_labeled("ПОДКЛЮЧЕНИЕ", row))
	left.add_child(_spacer(8))

	var solo := _button("ВОЙТИ В ОДИНОЧКУ", _on_solo)
	left.add_child(solo)
	var host := _button("СОЗДАТЬ CO-OP МИР", _on_host)
	left.add_child(host)
	var join := _button("ПОДКЛЮЧИТЬСЯ ПО IP", _on_join)
	left.add_child(join)
	_status = Label.new()
	_status.text = ""
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_color_override("font_color", Color(0.64, 0.75, 0.66))
	left.add_child(_status)

	var right := VBoxContainer.new()
	right.custom_minimum_size = Vector2(430, 0)
	right.add_theme_constant_override("separation", 12)
	root.add_child(right)
	right.add_child(_section("ГРАФИКА"))
	_quality = OptionButton.new()
	for q in ["Low — слабые ПК", "Medium", "High — рекомендуется", "Ultra — SDFGI"]:
		_quality.add_item(q)
	_quality.select(Game.quality)
	_quality.item_selected.connect(func(i: int):
		Game.quality = i
		Game.save_settings())
	right.add_child(_labeled("КАЧЕСТВО", _quality))
	_sensitivity = HSlider.new()
	_sensitivity.min_value = 0.0005
	_sensitivity.max_value = 0.006
	_sensitivity.step = 0.0001
	_sensitivity.value = Game.mouse_sensitivity
	_sensitivity.value_changed.connect(func(v: float):
		Game.mouse_sensitivity = v
		Game.save_settings())
	right.add_child(_labeled("ЧУВСТВИТЕЛЬНОСТЬ МЫШИ", _sensitivity))
	_volume = HSlider.new()
	_volume.min_value = 0.0
	_volume.max_value = 1.0
	_volume.step = 0.02
	_volume.value = Game.master_volume
	_volume.value_changed.connect(func(v: float):
		Game.master_volume = v
		Game.save_settings())
	right.add_child(_labeled("ГРОМКОСТЬ", _volume))
	right.add_child(_section("ГОЛОСОВОЙ ЧАТ"))
	_ptt = CheckBox.new()
	_ptt.text = "Push-to-talk на V (иначе открытый микрофон)"
	_ptt.button_pressed = Game.push_to_talk
	_ptt.toggled.connect(func(on: bool):
		Game.push_to_talk = on
		Game.open_mic = not on
		Game.save_settings())
	right.add_child(_ptt)
	_captions = CheckBox.new()
	_captions.text = "Субтитры звуковых событий"
	_captions.button_pressed = Game.captions_enabled
	_captions.toggled.connect(func(on: bool):
		Game.captions_enabled = on
		Game.save_settings())
	right.add_child(_captions)
	right.add_child(_section("УПРАВЛЕНИЕ"))
	var controls := Label.new()
	controls.text = "WASD — движение, мышь — обзор\nSpace — прыжок / удержание: толчок вверх от низкого препятствия / вертикальный бег\nQ — разворот на стене / на 180°\nУдерживать E — толчок вперёд от низкого препятствия\nC / Ctrl — подкат; удержание перед приземлением — перекат\nF — фонарик\nV — говорить, F3 — отладка, Esc — пауза"
	controls.add_theme_font_size_override("font_size", 14)
	controls.add_theme_color_override("font_color", Color(0.55, 0.6, 0.57))
	right.add_child(controls)
	var net_info := Label.new()
	net_info.text = "Porthole: хост создаёт мир, второй игрок вводит виртуальный IP хоста. Порт UDP %d. Микрофон использует системное устройство ввода." % Game.DEFAULT_PORT
	net_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	net_info.add_theme_font_size_override("font_size", 12)
	net_info.add_theme_color_override("font_color", Color(0.43, 0.5, 0.47))
	right.add_child(net_info)
	var ips := Net.local_addresses()
	if not ips.is_empty():
		net_info.text += "\nЛокальные адреса: " + ", ".join(PackedStringArray(ips))


func _spacer(h: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	return c


func _section(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", Color(0.45, 0.54, 0.49))
	return l


func _labeled(label: String, control: Control) -> VBoxContainer:
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	var l := Label.new()
	l.text = label
	l.add_theme_font_size_override("font_size", 11)
	l.add_theme_color_override("font_color", Color(0.48, 0.53, 0.5))
	vb.add_child(l)
	vb.add_child(control)
	return vb


func _line(placeholder: String, value: String) -> LineEdit:
	var e := LineEdit.new()
	e.placeholder_text = placeholder
	e.text = value
	e.custom_minimum_size = Vector2(0, 36)
	return e


func _button(text: String, callback: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 44)
	b.pressed.connect(callback)
	return b


func _seed_value() -> int:
	var s := _seed.text.strip_edges()
	if s.is_empty():
		return 0
	if s.is_valid_int():
		return int(s) & 0x7fffffff
	return absi(hash(s)) & 0x7fffffff


func _port_value() -> int:
	return clampi(_port.text.to_int(), 1, 65535)


func _save_identity() -> void:
	Game.player_name = _name.text.strip_edges().left(24)
	if Game.player_name.is_empty():
		Game.player_name = "Reader"
	Game.save_settings()


func _on_solo() -> void:
	_save_identity()
	solo_requested.emit(_seed_value())


func _on_host() -> void:
	_save_identity()
	host_requested.emit(_port_value(), _seed_value())


func _on_join() -> void:
	_save_identity()
	join_requested.emit(_ip.text.strip_edges(), _port_value())


func set_status(text: String) -> void:
	_status.text = text


func set_busy(busy: bool) -> void:
	for b in find_children("*", "Button", true, false):
		(b as Button).disabled = busy