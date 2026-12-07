extends CanvasLayer
## Интерфейс: эпичная заставка-загрузка, кинематографические титры, главное меню, пауза,
## настройки (вкладки, крупный читаемый текст), HUD.
## Базовое разрешение 1920×1080 (canvas_items stretch, aspect expand).

signal play_pressed
signal quit_pressed
signal skip_pressed
signal replay_intro_pressed

const GOLD := Color(1.0, 0.78, 0.24)
const GOLD_DARK := Color(0.16, 0.1, 0.0)
const PANEL := Color(0.075, 0.07, 0.095, 0.97)
const TEXT_DIM := Color(1, 1, 1, 0.72)

var font_reg: FontVariation
var font_bold: FontVariation
var font_black: FontVariation
var ui_theme: Theme

var loading: Control
var load_bar: ColorRect
var load_bar_glow: ColorRect
var load_pct: Label
var load_tip: Label
var load_title: Label
var load_sub: Label
var _tips: Array[String] = [
	"Свайп по правой части экрана — осмотреться",
	"Выключите свет — и исследуйте квартиру с фонариком",
	"Щипок двумя пальцами — приблизить или отдалить камеру",
	"Вид «с высоты» показывает всю квартиру целиком",
	"Сильнее отклоните джойстик — персонаж перейдёт на бег",
	"Квартира отсканирована в реальности и воссоздана в 3D",
]
var _tip_i := 0
var _tip_t := 0.0
var _progress_shown := 0.0
var _progress_target := 0.0

var cine: Control
var bar_top: ColorRect
var bar_bot: ColorRect
var cine_small: Label
var cine_big: Label
var cine_title: Label
var cine_flash: ColorRect
var cine_skip: Label
var _cine_tweens: Array[Tween] = []

var menu: Control
var menu_title: Label
var menu_sub: Label
var play_btn: Button
var settings_panel: Control
var tab_buttons: Array[Button] = []
var tab_pages: Array[Control] = []
var hud: Control
var fps_label: Label
var toast_label: Label
var hint_label: Label
var _toast_tw: Tween
var in_game := false
var click_player: AudioStreamPlayer
var shine_mat: ShaderMaterial


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_theme()
	click_player = AudioStreamPlayer.new()
	click_player.stream = load("res://assets/audio/click.wav")
	click_player.volume_db = -8.0
	add_child(click_player)
	_build_hud()
	_build_menu()
	_build_settings()
	_build_cinematic()
	_build_loading()


# ================================================================== тема
func _font(weight: int, spacing := 0) -> FontVariation:
	var base := load("res://assets/fonts/Montserrat.ttf") as FontFile
	var fv := FontVariation.new()
	fv.base_font = base
	var ts := TextServerManager.get_primary_interface()
	fv.variation_opentype = {ts.name_to_tag("wght"): weight}
	fv.spacing_glyph = spacing
	return fv


func _sb(color: Color, radius: int, border := 0, border_color := Color.TRANSPARENT, pad_h := 28, pad_v := 16) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(radius)
	s.set_border_width_all(border)
	s.border_color = border_color
	s.content_margin_left = pad_h
	s.content_margin_right = pad_h
	s.content_margin_top = pad_v
	s.content_margin_bottom = pad_v
	s.anti_aliasing = true
	return s


func _build_theme() -> void:
	font_reg = _font(500)
	font_bold = _font(700)
	font_black = _font(900, 2)
	ui_theme = Theme.new()
	ui_theme.default_font = font_reg
	ui_theme.default_font_size = 36
	ui_theme.set_stylebox("normal", "Button", _sb(Color(1, 1, 1, 0.09), 20, 2, Color(1, 1, 1, 0.14)))
	ui_theme.set_stylebox("hover", "Button", _sb(Color(1, 1, 1, 0.14), 20, 2, Color(1, 1, 1, 0.22)))
	ui_theme.set_stylebox("pressed", "Button", _sb(GOLD, 20, 2, GOLD))
	ui_theme.set_stylebox("hover_pressed", "Button", _sb(GOLD.lightened(0.08), 20, 2, GOLD))
	ui_theme.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	ui_theme.set_stylebox("disabled", "Button", _sb(Color(1, 1, 1, 0.04), 20))
	ui_theme.set_color("font_color", "Button", Color.WHITE)
	ui_theme.set_color("font_hover_color", "Button", Color.WHITE)
	ui_theme.set_color("font_focus_color", "Button", Color.WHITE)
	ui_theme.set_color("font_pressed_color", "Button", GOLD_DARK)
	ui_theme.set_color("font_hover_pressed_color", "Button", GOLD_DARK)
	ui_theme.set_font("font", "Button", font_bold)
	ui_theme.set_font_size("font_size", "Button", 34)
	ui_theme.set_stylebox("panel", "PanelContainer", _sb(PANEL, 34, 2, Color(1, 1, 1, 0.08), 48, 36))
	var track := _sb(Color(1, 1, 1, 0.18), 10, 0, Color.TRANSPARENT, 0, 7)
	ui_theme.set_stylebox("slider", "HSlider", track)
	var fill := _sb(GOLD, 10, 0, Color.TRANSPARENT, 0, 7)
	ui_theme.set_stylebox("grabber_area", "HSlider", fill)
	ui_theme.set_stylebox("grabber_area_highlight", "HSlider", fill)
	ui_theme.set_icon("grabber", "HSlider", _circle_tex(60, Color.WHITE))
	ui_theme.set_icon("grabber_highlight", "HSlider", _circle_tex(60, Color(1, 0.95, 0.82)))
	ui_theme.set_constant("separation", "VBoxContainer", 18)
	ui_theme.set_constant("separation", "HBoxContainer", 14)

	shine_mat = ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
uniform float width = 1200.0;
uniform float speed = 0.45;
varying vec2 lpos;
void vertex() { lpos = VERTEX; }
void fragment() {
	vec4 c = COLOR;
	float x = lpos.x / width;
	float p = fract(TIME * speed) * 2.4 - 0.7;
	float band = smoothstep(0.12, 0.0, abs(x - p - lpos.y / width * 0.25));
	c.rgb = mix(c.rgb, vec3(1.0, 0.97, 0.88), band * 0.85);
	COLOR = c;
}
"""
	shine_mat.shader = sh


func _circle_tex(size: int, color: Color) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var c := (size - 1) / 2.0
	for y in size:
		for x in size:
			var d := Vector2(x - c, y - c).length()
			var a := clampf(c - d, 0.0, 1.0)
			var rim := 1.0 if d < c - 5.0 else 0.85
			img.set_pixel(x, y, Color(color.r * rim, color.g * rim, color.b * rim, a))
	return ImageTexture.create_from_image(img)


func _root(name: String) -> Control:
	var c := Control.new()
	c.name = name
	c.theme = ui_theme
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(c)
	return c


func _label(text: String, size: int, f: Font = null, color := Color.WHITE, outline := 0) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", f if f else font_reg)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if outline > 0:
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
		l.add_theme_constant_override("outline_size", outline)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _button(text: String, cb: Callable, primary := false, min_w := 520.0, h := 112.0) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(min_w, h)
	b.add_theme_font_size_override("font_size", 40)
	if primary:
		b.add_theme_stylebox_override("normal", _sb(GOLD, 24))
		b.add_theme_stylebox_override("hover", _sb(GOLD.lightened(0.12), 24))
		b.add_theme_stylebox_override("pressed", _sb(GOLD.darkened(0.15), 24))
		for k in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			b.add_theme_color_override(k, GOLD_DARK)
	b.pressed.connect(func():
		click_player.play()
		cb.call())
	return b


func _center_box(parent: Control) -> VBoxContainer:
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(cc)
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cc.add_child(v)
	return v


# ================================================================== заставка-загрузка
func _build_loading() -> void:
	loading = _root("Loading")
	loading.mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := ColorRect.new()
	bg.color = Color(0.02, 0.018, 0.025)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	loading.add_child(bg)
	# мягкое золотое свечение в центре
	var glow := TextureRect.new()
	var g := Gradient.new()
	g.colors = PackedColorArray([Color(1.0, 0.7, 0.25, 0.22), Color(1.0, 0.6, 0.2, 0.0)])
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	gt.width = 256
	gt.height = 256
	glow.texture = gt
	glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	glow.stretch_mode = TextureRect.STRETCH_SCALE
	glow.set_anchors_preset(Control.PRESET_FULL_RECT)
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	loading.add_child(glow)
	var tw0 := create_tween().set_loops()
	tw0.tween_property(glow, "modulate:a", 0.55, 2.0).set_trans(Tween.TRANS_SINE)
	tw0.tween_property(glow, "modulate:a", 1.0, 2.0).set_trans(Tween.TRANS_SINE)
	# золотая пыль
	var dust := CPUParticles2D.new()
	dust.amount = 70
	dust.lifetime = 7.0
	dust.preprocess = 7.0
	dust.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	dust.emission_rect_extents = Vector2(1100, 600)
	dust.position = Vector2(960, 560)
	dust.direction = Vector2(0, -1)
	dust.spread = 30.0
	dust.gravity = Vector2.ZERO
	dust.initial_velocity_min = 8.0
	dust.initial_velocity_max = 32.0
	dust.scale_amount_min = 1.5
	dust.scale_amount_max = 4.5
	var cr := Gradient.new()
	cr.colors = PackedColorArray([Color(1, 0.8, 0.35, 0.0), Color(1, 0.8, 0.35, 0.8), Color(1, 0.8, 0.35, 0.0)])
	cr.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	dust.color_ramp = cr
	loading.add_child(dust)

	var v := _center_box(loading)
	v.add_theme_constant_override("separation", 22)
	var top := _label("ИНТЕРАКТИВНЫЙ 3D-СКАН", 30, _font(600, 10), Color(1, 1, 1, 0.55))
	v.add_child(top)
	load_title = _label("КВАРТИРА 3D", 168, font_black, GOLD)
	load_title.material = shine_mat
	load_title.pivot_offset = Vector2(600, 100)
	v.add_child(load_title)
	load_sub = _label("В главной роли — Владимир Путин", 40, font_bold, Color(1, 1, 1, 0.9))
	v.add_child(load_sub)
	var sp := Control.new()
	sp.custom_minimum_size = Vector2(0, 50)
	v.add_child(sp)
	# полоса прогресса
	var bar_bg := ColorRect.new()
	bar_bg.color = Color(1, 1, 1, 0.12)
	bar_bg.custom_minimum_size = Vector2(980, 8)
	bar_bg.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(bar_bg)
	load_bar_glow = ColorRect.new()
	load_bar_glow.color = Color(1.0, 0.75, 0.3, 0.35)
	load_bar_glow.position = Vector2(0, -6)
	load_bar_glow.size = Vector2(0, 20)
	bar_bg.add_child(load_bar_glow)
	load_bar = ColorRect.new()
	load_bar.color = GOLD
	load_bar.size = Vector2(0, 8)
	bar_bg.add_child(load_bar)
	load_pct = _label("ЗАГРУЗКА  0%", 30, _font(700, 6), Color(1, 1, 1, 0.8))
	v.add_child(load_pct)
	load_tip = _label(_tips[0], 32, font_reg, Color(1, 1, 1, 0.6))
	v.add_child(load_tip)

	# появление: заголовок «вырастает» из темноты
	for c in [top, load_title, load_sub, load_pct, load_tip]:
		c.modulate.a = 0.0
	load_title.scale = Vector2(0.86, 0.86)
	var tw := create_tween()
	tw.tween_property(top, "modulate:a", 1.0, 0.8)
	tw.parallel().tween_property(load_title, "modulate:a", 1.0, 1.6).set_delay(0.3)
	tw.parallel().tween_property(load_title, "scale", Vector2.ONE, 3.0).set_delay(0.3).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(load_sub, "modulate:a", 1.0, 1.2).set_delay(1.3)
	tw.parallel().tween_property(load_pct, "modulate:a", 1.0, 0.8).set_delay(0.6)
	tw.parallel().tween_property(load_tip, "modulate:a", 1.0, 0.8).set_delay(1.8)


func set_progress(p: float) -> void:
	_progress_target = clampf(p, 0.0, 1.0)


func hide_loading(time := 0.9) -> void:
	var tw := create_tween()
	tw.tween_property(loading, "modulate:a", 0.0, time)
	tw.tween_callback(loading.hide)


# ================================================================== кинематографические титры
func _build_cinematic() -> void:
	cine = _root("Cinematic")
	cine.mouse_filter = Control.MOUSE_FILTER_STOP
	cine.gui_input.connect(func(e):
		if (e is InputEventScreenTouch and e.pressed) or (e is InputEventMouseButton and e.pressed):
			skip_pressed.emit())
	bar_top = ColorRect.new()
	bar_top.color = Color.BLACK
	bar_top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	bar_top.offset_bottom = 0
	cine.add_child(bar_top)
	bar_bot = ColorRect.new()
	bar_bot.color = Color.BLACK
	bar_bot.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bar_bot.offset_top = 0
	cine.add_child(bar_bot)
	var v := _center_box(cine)
	v.add_theme_constant_override("separation", 10)
	cine_small = _label("", 34, _font(600, 12), Color(1, 1, 1, 0.85), 10)
	v.add_child(cine_small)
	cine_big = _label("", 92, font_black, Color.WHITE, 16)
	v.add_child(cine_big)
	cine_title = _label("КВАРТИРА 3D", 200, font_black, GOLD)
	cine_title.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	cine_title.add_theme_constant_override("shadow_offset_x", 0)
	cine_title.add_theme_constant_override("shadow_offset_y", 8)
	cine_title.add_theme_constant_override("shadow_outline_size", 18)
	cine_title.material = shine_mat
	cine_title.pivot_offset = Vector2(700, 120)
	v.add_child(cine_title)
	cine_flash = ColorRect.new()
	cine_flash.color = Color(1, 0.95, 0.85, 0.0)
	cine_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	cine_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cine.add_child(cine_flash)
	cine_skip = _label("Нажмите, чтобы пропустить  ›", 30, font_bold, Color(1, 1, 1, 0.6))
	cine_skip.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	cine_skip.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	cine_skip.grow_vertical = Control.GROW_DIRECTION_BEGIN
	cine_skip.offset_right = -60
	cine_skip.offset_bottom = -44
	cine.add_child(cine_skip)
	cine.hide()


func _caption(l: Label, text: String, at: float, dur: float, tw: Tween) -> void:
	tw.tween_callback(func():
		l.text = text
		l.modulate.a = 0.0
		l.scale = Vector2(1.06, 1.06)
		l.pivot_offset = l.size * 0.5
		var t2 := create_tween()
		t2.tween_property(l, "modulate:a", 1.0, 0.7)
		t2.parallel().tween_property(l, "scale", Vector2.ONE, dur).set_trans(Tween.TRANS_SINE)
		t2.tween_interval(maxf(dur - 1.4, 0.2))
		t2.tween_property(l, "modulate:a", 0.0, 0.7)).set_delay(at)


## Титры заставки. Длительность ~10.5 с; удар музыки на 7.0 с.
func start_cinematic() -> void:
	cine.show()
	cine.modulate.a = 1.0
	cine_small.text = ""
	cine_big.text = ""
	cine_title.modulate.a = 0.0
	cine_skip.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(bar_top, "offset_bottom", 132.0, 1.2).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(bar_bot, "offset_top", -132.0, 1.2).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(cine_skip, "modulate:a", 1.0, 0.8).set_delay(1.0)
	var caps := create_tween().set_parallel(true)
	_cine_tweens = [tw, caps]
	_caption(cine_small, "ПО МОТИВАМ РЕАЛЬНОГО 3D-СКАНА", 0.8, 2.6, caps)
	caps.tween_callback(func():
		cine_small.text = "В ГЛАВНОЙ РОЛИ"
		cine_small.modulate.a = 0.0
		cine_big.text = "ВЛАДИМИР ПУТИН"
		cine_big.modulate.a = 0.0
		cine_big.pivot_offset = cine_big.size * 0.5
		cine_big.scale = Vector2(1.12, 1.12)
		var t2 := create_tween()
		t2.tween_property(cine_small, "modulate:a", 1.0, 0.6)
		t2.parallel().tween_property(cine_big, "modulate:a", 1.0, 0.9).set_delay(0.25)
		t2.parallel().tween_property(cine_big, "scale", Vector2.ONE, 3.0).set_trans(Tween.TRANS_SINE)
		t2.tween_interval(1.0)
		t2.tween_property(cine_small, "modulate:a", 0.0, 0.5)
		t2.parallel().tween_property(cine_big, "modulate:a", 0.0, 0.5)).set_delay(3.7)
	# удар: вспышка + огромный титул
	caps.tween_callback(func():
		cine_small.text = ""
		cine_big.text = ""
		cine_flash.color.a = 0.75
		cine_title.modulate.a = 1.0
		cine_title.scale = Vector2(1.35, 1.35)
		var t3 := create_tween()
		t3.tween_property(cine_flash, "color:a", 0.0, 1.1).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
		t3.parallel().tween_property(cine_title, "scale", Vector2.ONE, 0.9).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
		t3.parallel().tween_property(cine_title, "scale", Vector2(0.94, 0.94), 2.4).set_delay(0.9)
		t3.parallel().tween_property(cine_title, "modulate:a", 0.0, 0.8).set_delay(2.3)).set_delay(7.0)


func end_cinematic() -> void:
	for t in _cine_tweens:
		if t and t.is_valid():
			t.kill()
	_cine_tweens.clear()
	cine_flash.color.a = 0.0
	var tw := create_tween()
	tw.tween_property(bar_top, "offset_bottom", 0.0, 0.8).set_trans(Tween.TRANS_CUBIC)
	tw.parallel().tween_property(bar_bot, "offset_top", 0.0, 0.8).set_trans(Tween.TRANS_CUBIC)
	tw.parallel().tween_property(cine_title, "modulate:a", 0.0, 0.25)
	tw.parallel().tween_property(cine_big, "modulate:a", 0.0, 0.25)
	tw.parallel().tween_property(cine_small, "modulate:a", 0.0, 0.25)
	tw.parallel().tween_property(cine_skip, "modulate:a", 0.0, 0.2)
	tw.tween_callback(cine.hide)


# ================================================================== меню
func _build_menu() -> void:
	menu = _root("Menu")
	menu.mouse_filter = Control.MOUSE_FILTER_STOP
	var shade := TextureRect.new()
	var g := Gradient.new()
	g.colors = PackedColorArray([Color(0.02, 0.02, 0.03, 0.94), Color(0.02, 0.02, 0.03, 0.6), Color(0.02, 0.02, 0.03, 0.0)])
	g.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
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
	m.add_theme_constant_override("margin_left", 120)
	m.add_theme_constant_override("margin_top", 50)
	m.add_theme_constant_override("margin_bottom", 50)
	menu.add_child(m)
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 22)
	m.add_child(v)
	menu_title = _label("КВАРТИРА 3D", 120, font_black, GOLD)
	menu_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	menu_title.material = shine_mat
	v.add_child(menu_title)
	menu_sub = _label("В главной роли — Владимир Путин", 38, font_bold, TEXT_DIM)
	menu_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	v.add_child(menu_sub)
	var sp := Control.new()
	sp.custom_minimum_size = Vector2(0, 24)
	v.add_child(sp)
	play_btn = _button("Играть", func(): play_pressed.emit(), true)
	v.add_child(play_btn)
	v.add_child(_button("Настройки", func(): open_settings()))
	v.add_child(_button("Выход", func(): quit_pressed.emit()))
	var ver := _label("v1.1 · Godot 4.7 · Android", 24, font_reg, Color(1, 1, 1, 0.4))
	ver.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	v.add_child(ver)
	menu.hide()


func show_menu(paused: bool) -> void:
	in_game = paused
	play_btn.text = "Продолжить" if paused else "Играть"
	menu_title.text = "ПАУЗА" if paused else "КВАРТИРА 3D"
	menu_sub.text = "Игра приостановлена" if paused else "В главной роли — Владимир Путин"
	hud.hide()
	settings_panel.hide()
	menu.modulate.a = 0.0
	menu.show()
	create_tween().tween_property(menu, "modulate:a", 1.0, 0.4)


func hide_menu() -> void:
	menu.hide()
	settings_panel.hide()
	hud.show()


func is_menu_open() -> bool:
	return menu.visible or settings_panel.visible


# ================================================================== настройки (вкладки)
func _row(parent: Control, title: String, ctrl: Control) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 28)
	var l := _label(title, 36, font_bold, Color.WHITE)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	l.custom_minimum_size = Vector2(440, 96)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	h.add_child(l)
	ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ctrl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(ctrl)
	parent.add_child(h)


func _segment(options: Array, current: int, cb: Callable) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	var group := ButtonGroup.new()
	for i in options.size():
		var b := Button.new()
		b.text = options[i]
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = (i == current)
		b.custom_minimum_size = Vector2(0, 92)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 32)
		b.clip_text = false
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
	h.add_theme_constant_override("separation", 24)
	var s := HSlider.new()
	s.min_value = minv
	s.max_value = maxv
	s.step = step
	s.value = current
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.custom_minimum_size = Vector2(0, 92)
	var l := _label(fmt % current, 36, font_bold, GOLD)
	l.custom_minimum_size = Vector2(150, 0)
	s.value_changed.connect(func(v):
		l.text = fmt % v
		cb.call(v))
	h.add_child(s)
	h.add_child(l)
	return h


func _page() -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 22)
	v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tab_pages.append(v)
	return v


func _build_settings() -> void:
	settings_panel = _root("Settings")
	settings_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	settings_panel.add_child(dim)
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	settings_panel.add_child(cc)
	var pc := PanelContainer.new()
	pc.custom_minimum_size = Vector2(1500, 0)
	cc.add_child(pc)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 26)
	pc.add_child(outer)
	# заголовок
	var head := HBoxContainer.new()
	var t := _label("Настройки", 56, font_black, GOLD)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	head.add_child(_button("Готово", func(): close_settings(), true, 260.0, 96.0))
	outer.add_child(head)
	# вкладки
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 12)
	outer.add_child(tabs)
	var tg := ButtonGroup.new()
	var names := ["Графика", "Камера", "Управление", "Звук"]
	for i in names.size():
		var b := Button.new()
		b.text = names[i]
		b.toggle_mode = true
		b.button_group = tg
		b.button_pressed = i == 0
		b.custom_minimum_size = Vector2(0, 88)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 34)
		var idx := i
		b.pressed.connect(func():
			click_player.play()
			_show_tab(idx))
		tabs.add_child(b)
		tab_buttons.append(b)
	var sep := ColorRect.new()
	sep.color = Color(1, 1, 1, 0.1)
	sep.custom_minimum_size = Vector2(0, 2)
	outer.add_child(sep)
	var pages := Control.new()
	pages.custom_minimum_size = Vector2(0, 480)
	outer.add_child(pages)

	var p0 := _page()
	_row(p0, "Качество графики", _segment(Settings.QUALITY_NAMES, Settings.quality,
		func(i): Settings.set_value("quality", i)))
	var si := Settings.SCALES.find(Settings.world_scale)
	_row(p0, "Размер квартиры", _segment(["×1", "×1.6", "×2.2"], si,
		func(i): Settings.set_value("world_scale", Settings.SCALES[i])))
	_row(p0, "Свет в квартире", _toggle(Settings.lights_on, func(on): Settings.set_value("lights_on", on)))
	_row(p0, "Счётчик FPS", _toggle(Settings.show_fps, func(on): Settings.set_value("show_fps", on)))

	var p1 := _page()
	_row(p1, "Режим камеры", _segment(["3-е лицо", "1-е лицо", "С высоты"], Settings.camera_mode,
		func(i): Settings.set_value("camera_mode", i)))
	_row(p1, "Угол обзора", _slider(55, 95, 1, Settings.fov, "%d°",
		func(x): Settings.set_value("fov", x)))
	_row(p1, "Покачивание головы", _toggle(Settings.head_bob, func(on): Settings.set_value("head_bob", on)))

	var p2 := _page()
	_row(p2, "Чувствительность", _slider(0.3, 2.5, 0.05, Settings.sensitivity, "%.2f",
		func(x): Settings.set_value("sensitivity", x)))
	_row(p2, "Инверсия по вертикали", _toggle(Settings.invert_y, func(on): Settings.set_value("invert_y", on)))
	_row(p2, "Вибрация", _toggle(Settings.vibration, func(on): Settings.set_value("vibration", on)))

	var p3 := _page()
	_row(p3, "Громкость", _slider(0, 1, 0.05, Settings.volume, "%.2f",
		func(x): Settings.set_value("volume", x)))
	var rp := _button("Показать заставку", func():
		close_settings()
		replay_intro_pressed.emit(), false, 520.0, 92.0)
	_row(p3, "Заставка", rp)
	var credits := _label("Скан квартиры — pupkinartem1221-lab. Персонаж — стилизация на базе MakeHuman (CC0), " +
		"анимации — Quaternius UAL (CC0). Шрифт Montserrat (OFL). Движок Godot (MIT).", 26, font_reg, Color(1, 1, 1, 0.5))
	credits.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	credits.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	credits.custom_minimum_size = Vector2(1380, 0)
	p3.add_child(credits)

	for p in tab_pages:
		p.set_anchors_preset(Control.PRESET_FULL_RECT)
		pages.add_child(p)
	_show_tab(0)
	settings_panel.hide()


func _show_tab(i: int) -> void:
	for k in tab_pages.size():
		tab_pages[k].visible = k == i
		if k < tab_buttons.size():
			tab_buttons[k].set_pressed_no_signal(k == i)


func open_settings() -> void:
	settings_panel.modulate.a = 0.0
	settings_panel.show()
	create_tween().tween_property(settings_panel, "modulate:a", 1.0, 0.2)


func close_settings() -> void:
	settings_panel.hide()


# ================================================================== HUD
func _build_hud() -> void:
	hud = _root("HUD")
	fps_label = _label("", 30, font_bold, Color(1, 1, 1, 0.85), 8)
	fps_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	fps_label.position = Vector2(40, 30)
	hud.add_child(fps_label)

	toast_label = _label("", 42, font_bold, Color.WHITE, 12)
	toast_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	toast_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	toast_label.offset_top = 50
	toast_label.modulate.a = 0.0
	hud.add_child(toast_label)

	hint_label = _label("", 34, font_bold, Color.WHITE, 12)
	hint_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	hint_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	hint_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	hint_label.offset_bottom = -48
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


func _process(delta: float) -> void:
	if hud.visible:
		fps_label.visible = Settings.show_fps
		if Settings.show_fps:
			fps_label.text = "%d FPS" % Engine.get_frames_per_second()
	if loading.visible:
		_progress_shown = move_toward(_progress_shown, _progress_target, delta * 0.9)
		var w := 980.0 * _progress_shown
		load_bar.size.x = w
		load_bar_glow.size.x = w
		load_pct.text = "ЗАГРУЗКА  %d%%" % int(round(_progress_shown * 100.0))
		_tip_t += delta
		if _tip_t > 3.2:
			_tip_t = 0.0
			_tip_i = (_tip_i + 1) % _tips.size()
			var tw := create_tween()
			tw.tween_property(load_tip, "modulate:a", 0.0, 0.3)
			tw.tween_callback(func(): load_tip.text = _tips[_tip_i])
			tw.tween_property(load_tip, "modulate:a", 1.0, 0.3)
		shine_mat.set_shader_parameter("width", 1250.0)


func progress_done() -> bool:
	return _progress_shown >= 0.999
