extends CanvasLayer
## Интерфейс: загрузка, главное меню, пауза, настройки, HUD.

signal play_pressed
signal quit_pressed

const GOLD := Color(1.0, 0.78, 0.24)
const PANEL := Color(0.09, 0.08, 0.12, 0.88)

var font_reg: FontVariation
var font_bold: FontVariation
var ui_theme: Theme

var loading: Control
var menu: Control
var menu_title: Label
var menu_sub: Label
var play_btn: Button
var settings_panel: Control
var hud: Control
var fps_label: Label
var toast_label: Label
var hint_label: Label
var _toast_tw: Tween
var in_game := false
var click_player: AudioStreamPlayer


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_theme()
	click_player = AudioStreamPlayer.new()
	click_player.stream = load("res://assets/audio/click.wav")
	click_player.volume_db = -8.0
	add_child(click_player)
	_build_loading()
	_build_hud()
	_build_menu()
	_build_settings()


# ------------------------------------------------------------------ тема
func _font(weight: int) -> FontVariation:
	var base := load("res://assets/fonts/Montserrat.ttf") as FontFile
	var fv := FontVariation.new()
	fv.base_font = base
	var ts := TextServerManager.get_primary_interface()
	fv.variation_opentype = {ts.name_to_tag("wght"): weight}
	return fv


func _sb(color: Color, radius: int, border := 0, border_color := Color.TRANSPARENT) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(radius)
	s.set_border_width_all(border)
	s.border_color = border_color
	s.content_margin_left = 24
	s.content_margin_right = 24
	s.content_margin_top = 14
	s.content_margin_bottom = 14
	s.anti_aliasing = true
	return s


func _build_theme() -> void:
	font_reg = _font(500)
	font_bold = _font(800)
	ui_theme = Theme.new()
	ui_theme.default_font = font_reg
	ui_theme.default_font_size = 26
	ui_theme.set_stylebox("normal", "Button", _sb(Color(1, 1, 1, 0.10), 18, 2, Color(1, 1, 1, 0.12)))
	ui_theme.set_stylebox("hover", "Button", _sb(Color(1, 1, 1, 0.16), 18, 2, Color(1, 1, 1, 0.2)))
	ui_theme.set_stylebox("pressed", "Button", _sb(GOLD, 18))
	ui_theme.set_stylebox("hover_pressed", "Button", _sb(GOLD.lightened(0.1), 18))
	ui_theme.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	ui_theme.set_stylebox("disabled", "Button", _sb(Color(1, 1, 1, 0.05), 18))
	ui_theme.set_color("font_color", "Button", Color.WHITE)
	ui_theme.set_color("font_hover_color", "Button", Color.WHITE)
	ui_theme.set_color("font_pressed_color", "Button", Color(0.16, 0.1, 0.0))
	ui_theme.set_color("font_hover_pressed_color", "Button", Color(0.16, 0.1, 0.0))
	ui_theme.set_font("font", "Button", font_bold)
	ui_theme.set_stylebox("panel", "Panel", _sb(PANEL, 28, 1, Color(1, 1, 1, 0.08)))
	ui_theme.set_stylebox("panel", "PanelContainer", _sb(PANEL, 28, 1, Color(1, 1, 1, 0.08)))
	# слайдер
	var track := _sb(Color(1, 1, 1, 0.15), 8)
	track.content_margin_top = 6
	track.content_margin_bottom = 6
	ui_theme.set_stylebox("slider", "HSlider", track)
	var fill := _sb(GOLD, 8)
	fill.content_margin_top = 6
	fill.content_margin_bottom = 6
	ui_theme.set_stylebox("grabber_area", "HSlider", fill)
	ui_theme.set_stylebox("grabber_area_highlight", "HSlider", fill)
	ui_theme.set_icon("grabber", "HSlider", _circle_tex(40, Color.WHITE))
	ui_theme.set_icon("grabber_highlight", "HSlider", _circle_tex(40, Color(1, 0.95, 0.8)))
	ui_theme.set_constant("separation", "VBoxContainer", 16)
	ui_theme.set_constant("separation", "HBoxContainer", 12)
	# скролл
	ui_theme.set_stylebox("scroll", "VScrollBar", _sb(Color(1, 1, 1, 0.05), 6))
	ui_theme.set_stylebox("grabber", "VScrollBar", _sb(Color(1, 1, 1, 0.3), 6))


func _circle_tex(size: int, color: Color) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var c := (size - 1) / 2.0
	for y in size:
		for x in size:
			var d := Vector2(x - c, y - c).length()
			var a := clampf(c - d, 0.0, 1.0)
			img.set_pixel(x, y, Color(color.r, color.g, color.b, a))
	return ImageTexture.create_from_image(img)


func _root(name: String) -> Control:
	var c := Control.new()
	c.name = name
	c.theme = ui_theme
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(c)
	return c


func _label(text: String, size: int, bold := false, color := Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font_bold if bold else font_reg)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l


func _button(text: String, cb: Callable, primary := false, min_w := 440.0) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(min_w, 86)
	b.add_theme_font_size_override("font_size", 30)
	if primary:
		b.add_theme_stylebox_override("normal", _sb(GOLD, 22))
		b.add_theme_stylebox_override("hover", _sb(GOLD.lightened(0.12), 22))
		b.add_theme_stylebox_override("pressed", _sb(GOLD.darkened(0.15), 22))
		b.add_theme_color_override("font_color", Color(0.16, 0.1, 0.0))
		b.add_theme_color_override("font_hover_color", Color(0.16, 0.1, 0.0))
		b.add_theme_color_override("font_pressed_color", Color(0.16, 0.1, 0.0))
	b.pressed.connect(func():
		click_player.play()
		cb.call())
	return b


# ------------------------------------------------------------------ загрузка
func _build_loading() -> void:
	loading = _root("Loading")
	loading.mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := ColorRect.new()
	bg.color = Color(0.055, 0.05, 0.07)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	loading.add_child(bg)
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_CENTER)
	v.grow_horizontal = Control.GROW_DIRECTION_BOTH
	v.grow_vertical = Control.GROW_DIRECTION_BOTH
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	loading.add_child(v)
	v.add_child(_label("КВАРТИРА 3D", 64, true, GOLD))
	v.add_child(_label("Загрузка 3D-скана…", 26, false, Color(1, 1, 1, 0.7)))


func hide_loading() -> void:
	var tw := create_tween()
	tw.tween_property(loading, "modulate:a", 0.0, 0.6)
	tw.tween_callback(loading.hide)


# ------------------------------------------------------------------ меню
func _build_menu() -> void:
	menu = _root("Menu")
	menu.mouse_filter = Control.MOUSE_FILTER_STOP
	var shade := TextureRect.new()
	var g := Gradient.new()
	g.colors = PackedColorArray([Color(0.03, 0.03, 0.05, 0.92), Color(0.03, 0.03, 0.05, 0.55), Color(0.03, 0.03, 0.05, 0.0)])
	g.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill_from = Vector2(0, 0.5)
	gt.fill_to = Vector2(1, 0.5)
	shade.texture = gt
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu.add_child(shade)

	var m := MarginContainer.new()
	m.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	m.add_theme_constant_override("margin_left", 90)
	m.add_theme_constant_override("margin_top", 40)
	m.add_theme_constant_override("margin_bottom", 40)
	menu.add_child(m)
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 18)
	m.add_child(v)
	menu_title = _label("КВАРТИРА 3D", 78, true, GOLD)
	menu_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	v.add_child(menu_title)
	menu_sub = _label("Прогулка по реалистичному 3D-скану", 28, false, Color(1, 1, 1, 0.75))
	menu_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	v.add_child(menu_sub)
	var sp := Control.new()
	sp.custom_minimum_size = Vector2(0, 26)
	v.add_child(sp)
	play_btn = _button("Играть", func(): play_pressed.emit(), true)
	v.add_child(play_btn)
	v.add_child(_button("Настройки", func(): open_settings()))
	v.add_child(_button("Выход", func(): quit_pressed.emit()))
	var ver := _label("v1.0 · Godot 4.7 · Android", 18, false, Color(1, 1, 1, 0.35))
	ver.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	v.add_child(ver)
	menu.hide()


func show_menu(paused: bool) -> void:
	in_game = paused
	play_btn.text = "Продолжить" if paused else "Играть"
	menu_title.text = "ПАУЗА" if paused else "КВАРТИРА 3D"
	menu_sub.text = "Игра приостановлена" if paused else "Прогулка по реалистичному 3D-скану"
	hud.hide()
	settings_panel.hide()
	menu.modulate.a = 0.0
	menu.show()
	create_tween().tween_property(menu, "modulate:a", 1.0, 0.35)


func hide_menu() -> void:
	menu.hide()
	settings_panel.hide()
	hud.show()


func is_menu_open() -> bool:
	return menu.visible or settings_panel.visible


# ------------------------------------------------------------------ настройки
func _row(parent: Control, title: String, ctrl: Control) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 20)
	var l := _label(title, 26, false, Color(1, 1, 1, 0.9))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	l.custom_minimum_size = Vector2(330, 0)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(l)
	ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(ctrl)
	parent.add_child(h)


func _segment(options: Array, current: int, cb: Callable) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	var group := ButtonGroup.new()
	for i in options.size():
		var b := Button.new()
		b.text = options[i]
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = (i == current)
		b.custom_minimum_size = Vector2(0, 66)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 22)
		var idx := i
		b.pressed.connect(func():
			click_player.play()
			cb.call(idx))
		h.add_child(b)
	return h


func _toggle(current: bool, cb: Callable) -> HBoxContainer:
	return _segment(["Выкл", "Вкл"], 1 if current else 0, func(i): cb.call(i == 1))


func _slider(minv: float, maxv: float, step: float, current: float, fmt: String, cb: Callable) -> HBoxContainer:
	var h := HBoxContainer.new()
	var s := HSlider.new()
	s.min_value = minv
	s.max_value = maxv
	s.step = step
	s.value = current
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.custom_minimum_size = Vector2(0, 50)
	var l := _label(fmt % current, 24, true, GOLD)
	l.custom_minimum_size = Vector2(110, 0)
	s.value_changed.connect(func(v):
		l.text = fmt % v
		cb.call(v))
	h.add_child(s)
	h.add_child(l)
	return h


func _build_settings() -> void:
	settings_panel = _root("Settings")
	settings_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	settings_panel.add_child(dim)
	var pc := PanelContainer.new()
	pc.set_anchors_preset(Control.PRESET_FULL_RECT)
	pc.offset_left = 110
	pc.offset_right = -110
	pc.offset_top = 36
	pc.offset_bottom = -36
	settings_panel.add_child(pc)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 14)
	pc.add_child(outer)
	var head := HBoxContainer.new()
	var t := _label("Настройки", 40, true, GOLD)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	head.add_child(_button("Готово", func(): close_settings(), true, 220.0))
	outer.add_child(head)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(sc)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 18)
	sc.add_child(v)

	_row(v, "Качество графики", _segment(Settings.QUALITY_NAMES, Settings.quality,
		func(i): Settings.set_value("quality", i)))
	var si := Settings.SCALES.find(Settings.world_scale)
	_row(v, "Размер квартиры", _segment(["Обычный ×1", "Большой ×1.6", "Огромный ×2.2"], si,
		func(i): Settings.set_value("world_scale", Settings.SCALES[i])))
	_row(v, "Камера", _segment(["3-е лицо", "1-е лицо", "Сверху"], Settings.camera_mode,
		func(i): Settings.set_value("camera_mode", i)))
	_row(v, "Свет в квартире", _toggle(Settings.lights_on, func(on): Settings.set_value("lights_on", on)))
	_row(v, "Чувствительность", _slider(0.3, 2.5, 0.05, Settings.sensitivity, "%.2f",
		func(x): Settings.set_value("sensitivity", x)))
	_row(v, "Поле зрения (FOV)", _slider(55, 95, 1, Settings.fov, "%d°",
		func(x): Settings.set_value("fov", x)))
	_row(v, "Громкость", _slider(0, 1, 0.05, Settings.volume, "%.2f",
		func(x): Settings.set_value("volume", x)))
	_row(v, "Инверсия по вертикали", _toggle(Settings.invert_y, func(on): Settings.set_value("invert_y", on)))
	_row(v, "Покачивание головы", _toggle(Settings.head_bob, func(on): Settings.set_value("head_bob", on)))
	_row(v, "Вибрация", _toggle(Settings.vibration, func(on): Settings.set_value("vibration", on)))
	_row(v, "Показывать FPS", _toggle(Settings.show_fps, func(on): Settings.set_value("show_fps", on)))
	var credits := _label("Скан квартиры: pupkinartem1221-lab · Персонаж: MakeHuman / CharacterCreator (CC0)\n" +
		"Шрифт: Montserrat (OFL) · Движок: Godot Engine (MIT)", 18, false, Color(1, 1, 1, 0.4))
	credits.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(credits)
	settings_panel.hide()


func open_settings() -> void:
	settings_panel.show()


func close_settings() -> void:
	settings_panel.hide()


# ------------------------------------------------------------------ HUD
func _build_hud() -> void:
	hud = _root("HUD")
	fps_label = Label.new()
	fps_label.add_theme_font_override("font", font_bold)
	fps_label.add_theme_font_size_override("font_size", 22)
	fps_label.add_theme_color_override("font_color", Color(1, 1, 1, 0.8))
	fps_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	fps_label.add_theme_constant_override("outline_size", 6)
	fps_label.position = Vector2(30, 24)
	hud.add_child(fps_label)

	toast_label = _label("", 26, true)
	toast_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	toast_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	toast_label.offset_top = 40
	toast_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
	toast_label.add_theme_constant_override("outline_size", 8)
	toast_label.modulate.a = 0.0
	hud.add_child(toast_label)

	hint_label = _label("", 24, false)
	hint_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	hint_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	hint_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	hint_label.offset_bottom = -40
	hint_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	hint_label.add_theme_constant_override("outline_size", 8)
	hud.add_child(hint_label)
	hud.hide()


func toast(text: String, secs := 1.8) -> void:
	toast_label.text = text
	if _toast_tw:
		_toast_tw.kill()
	_toast_tw = create_tween()
	_toast_tw.tween_property(toast_label, "modulate:a", 1.0, 0.2)
	_toast_tw.tween_interval(secs)
	_toast_tw.tween_property(toast_label, "modulate:a", 0.0, 0.5)


func show_hint(text: String, secs := 7.0) -> void:
	hint_label.text = text
	hint_label.modulate.a = 1.0
	var tw := create_tween()
	tw.tween_interval(secs)
	tw.tween_property(hint_label, "modulate:a", 0.0, 1.2)


func _process(_delta: float) -> void:
	if hud.visible:
		fps_label.visible = Settings.show_fps
		if Settings.show_fps:
			fps_label.text = "%d FPS" % Engine.get_frames_per_second()
