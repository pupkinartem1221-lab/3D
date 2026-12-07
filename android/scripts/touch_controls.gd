extends Control
## Сенсорное управление: плавающий джойстик (левая часть экрана), обзор свайпом (правая часть),
## щипок двумя пальцами — зум, мультитач-кнопки (TouchScreenButton).

signal look_drag(rel: Vector2)
signal zoom(factor: float)
signal button(name: String)

const JOY_RADIUS := 95.0
const DEAD_ZONE := 0.08

var move_vec := Vector2.ZERO
var sprint_on := false
var enabled := false

var _joy_index := -1
var _joy_center := Vector2.ZERO
var _joy_pos := Vector2.ZERO
var _look := {}            # index -> Vector2
var _pinch_dist := 0.0
var _buttons := {}         # name -> TouchScreenButton
var _btn_size := {}        # name -> float (px)


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_add_button("jump", "jump", 190.0, "jump")
	_add_button("sprint", "sprint", 130.0)
	_add_button("camera", "camera", 104.0)
	_add_button("light", "light", 104.0)
	_add_button("pause", "pause", 92.0)
	get_viewport().size_changed.connect(_layout)
	_layout()


func _add_button(name: String, icon: String, px: float, action := "") -> void:
	var b := TouchScreenButton.new()
	b.texture_normal = load("res://assets/ui/%s.png" % icon)
	b.texture_pressed = load("res://assets/ui/%s_p.png" % icon)
	var s := px / 160.0
	b.scale = Vector2(s, s)
	if action != "":
		b.action = action
	b.passby_press = false
	b.visibility_mode = TouchScreenButton.VISIBILITY_ALWAYS
	b.pressed.connect(func(): _on_button(name))
	add_child(b)
	_buttons[name] = b
	_btn_size[name] = px


func _on_button(name: String) -> void:
	if not enabled:
		return
	if name == "sprint":
		sprint_on = not sprint_on
		_buttons["sprint"].modulate = Color(1.0, 0.82, 0.3) if sprint_on else Color.WHITE
	button.emit(name)


func set_sprint(on: bool) -> void:
	sprint_on = on
	_buttons["sprint"].modulate = Color(1.0, 0.82, 0.3) if sprint_on else Color.WHITE


func _layout() -> void:
	var vs := get_viewport_rect().size
	var m := 34.0
	_place("jump", Vector2(vs.x - m - 190.0, vs.y - m - 190.0))
	_place("sprint", Vector2(vs.x - m - 190.0 - 150.0, vs.y - m - 140.0))
	_place("camera", Vector2(vs.x - m - 120.0, vs.y - m - 190.0 - 140.0))
	_place("light", Vector2(vs.x - m - 120.0 - 130.0, vs.y - m - 190.0 - 120.0))
	_place("pause", Vector2(vs.x - m - 92.0, m))
	queue_redraw()


func _place(name: String, pos: Vector2) -> void:
	_buttons[name].position = pos


func _over_button(p: Vector2) -> bool:
	for name in _buttons:
		var b: TouchScreenButton = _buttons[name]
		if not b.visible:
			continue
		var r := Rect2(b.position, Vector2.ONE * _btn_size[name])
		if r.grow(10.0).has_point(p):
			return true
	return false


func set_visible_controls(on: bool) -> void:
	enabled = on
	visible = on
	if not on:
		_release_all()


func _release_all() -> void:
	_joy_index = -1
	move_vec = Vector2.ZERO
	_look.clear()
	_pinch_dist = 0.0
	queue_redraw()


func _input(event: InputEvent) -> void:
	if not enabled:
		return
	if event is InputEventScreenTouch:
		var e := event as InputEventScreenTouch
		if e.pressed:
			if _over_button(e.position):
				return
			if _joy_index == -1 and e.position.x < get_viewport_rect().size.x * 0.42:
				_joy_index = e.index
				_joy_center = e.position
				_joy_pos = e.position
				move_vec = Vector2.ZERO
			else:
				_look[e.index] = e.position
				if _look.size() == 2:
					var pts: Array = _look.values()
					_pinch_dist = (pts[0] as Vector2).distance_to(pts[1])
			queue_redraw()
		else:
			if e.index == _joy_index:
				_joy_index = -1
				move_vec = Vector2.ZERO
			_look.erase(e.index)
			if _look.size() < 2:
				_pinch_dist = 0.0
			queue_redraw()
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		if d.index == _joy_index:
			var off := d.position - _joy_center
			if off.length() > JOY_RADIUS:
				_joy_center += off - off.normalized() * JOY_RADIUS
				off = d.position - _joy_center
			_joy_pos = d.position
			var v := off / JOY_RADIUS
			move_vec = Vector2(v.x, -v.y) if v.length() > DEAD_ZONE else Vector2.ZERO
			queue_redraw()
		elif _look.has(d.index):
			if _look.size() >= 2:
				_look[d.index] = d.position
				var pts: Array = _look.values()
				var nd := (pts[0] as Vector2).distance_to(pts[1])
				if _pinch_dist > 0.0 and nd > 0.0:
					zoom.emit(_pinch_dist / nd)
				_pinch_dist = nd
			else:
				_look[d.index] = d.position
				look_drag.emit(d.relative)


func _draw() -> void:
	if not enabled:
		return
	var vs := get_viewport_rect().size
	if _joy_index >= 0:
		draw_circle(_joy_center, JOY_RADIUS + 18.0, Color(1, 1, 1, 0.10))
		draw_arc(_joy_center, JOY_RADIUS + 18.0, 0, TAU, 64, Color(1, 1, 1, 0.45), 3.0, true)
		var knob := _joy_center + (_joy_pos - _joy_center).limit_length(JOY_RADIUS)
		draw_circle(knob, 46.0, Color(1, 1, 1, 0.85))
	else:
		var c := Vector2(170.0, vs.y - 170.0)
		draw_circle(c, JOY_RADIUS + 18.0, Color(1, 1, 1, 0.06))
		draw_arc(c, JOY_RADIUS + 18.0, 0, TAU, 64, Color(1, 1, 1, 0.25), 3.0, true)
		draw_circle(c, 46.0, Color(1, 1, 1, 0.3))
