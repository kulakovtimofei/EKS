class_name PauseMenu
extends CanvasLayer
## Меню паузы: «Продолжить», «Начать заново», «Выход».
## Открывается по Esc, P или Start на геймпаде; игра на это время замирает.
## Живёт в автозагрузке Game, поэтому работает на любом уровне.

var _root: Control
var _first: Button
var _info: Label


func _ready() -> void:
	layer = 50
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.visible = false
	add_child(_root)

	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.02, 0.1, 0.72)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(center)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	center.add_child(box)

	var title := Label.new()
	title.text = "ПАУЗА"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 72)
	title.add_theme_color_override("font_color", Color("ffe600"))
	title.add_theme_color_override("font_outline_color", Color("2a0a4a"))
	title.add_theme_constant_override("outline_size", 12)
	box.add_child(title)

	_info = Label.new()
	_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_info.add_theme_font_size_override("font_size", 20)
	_info.add_theme_color_override("font_color", Color(1, 1, 1, 0.8))
	box.add_child(_info)

	_first = _button(box, "Продолжить", close)
	_button(box, "Начать заново", restart)
	if not OS.has_feature("web"):
		_button(box, "Выход", func() -> void: get_tree().quit())

	var hint := Label.new()
	hint.text = "↑ ↓ и Enter · Esc — назад в игру"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 16)
	hint.add_theme_color_override("font_color", Color(1, 1, 1, 0.55))
	box.add_child(hint)


func _button(parent: Control, text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(380, 58)
	b.add_theme_font_size_override("font_size", 28)
	b.add_theme_stylebox_override("normal", _style(Color(0.08, 0.05, 0.2, 0.9), Color("ff2bd6")))
	b.add_theme_stylebox_override("hover", _style(Color("ff2bd6"), Color("ffe600")))
	b.add_theme_stylebox_override("focus", _style(Color("ff2bd6"), Color("ffe600")))
	b.add_theme_stylebox_override("pressed", _style(Color("ffe600"), Color("ff2bd6")))
	b.add_theme_color_override("font_pressed_color", Color("2a0a4a"))
	b.pressed.connect(action)
	parent.add_child(b)
	return b


static func _style(fill: Color, border: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = fill
	s.border_color = border
	s.set_border_width_all(3)
	s.set_corner_radius_all(10)
	return s


func is_open() -> bool:
	return _root.visible


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("menu"):
		if is_open():
			close()
		else:
			open()
		get_viewport().set_input_as_handled()


func open() -> void:
	_root.visible = true
	get_tree().paused = true
	_info.text = "Счёт: %d" % Game.total_score
	_first.grab_focus()


func close() -> void:
	_root.visible = false
	get_tree().paused = false


## Начать заново: счёт и комбо обнуляются, уровень строится с нуля,
## время суток выбирается случайно.
func restart() -> void:
	close()
	Game.reset()
	get_tree().reload_current_scene()
