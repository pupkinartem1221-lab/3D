extends CharacterBody3D
## Персонаж: физика CharacterBody3D + AnimationTree на mocap-анимациях (Quaternius UAL, CC0),
## перенесённых на реалистичную модель. Подбор темпа шага под скорость (без «скольжения»),
## наклон корпуса в поворотах и при разгоне, звуки шагов по фактическому касанию стопы,
## прыжок с приседанием, падение, приземление с амортизацией, «живые» idle-паузы.

signal stepped(running: bool)
signal landed(strength: float)
signal jumped

const WALK_SPEED := 1.25
const RUN_SPEED := 4.2
const JUMP_VELOCITY := 3.9
const GRAVITY := 11.0
const ACCEL_GROUND := 7.5
const DECEL_GROUND := 9.0
const ACCEL_AIR := 1.6
const TURN_SPEED := 9.0
const JUMP_DELAY := 0.17       # приседание перед отрывом
const EYE_HEIGHT := 1.52
# естественные скорости клипов для этого скелета (см. tools/*.anims.json)
const WALK_NATURAL := 0.9
const RUN_NATURAL := 5.0

## x — вправо, y — вперёд, длина 0..1
var move_input := Vector2.ZERO
var sprint := false
var cam_yaw := 0.0
var first_person := false
var controls_enabled := false

var model: Node3D
var pivot: Node3D            # для наклонов корпуса
var anim_player: AnimationPlayer
var tree: AnimationTree
var playback: AnimationNodeStateMachinePlayback
var skeleton: Skeleton3D
var meshes: Array[MeshInstance3D] = []

var facing := 0.0
var speed := 0.0
var air_time := 0.0
var jump_timer := -1.0
var jump_elapsed := 0.0
var was_on_floor := true
var idle_timer := 0.0
var idle_next := 9.0
var fall_speed := 0.0
var lean := Vector2.ZERO      # x — крен, y — тангаж
var _prev_facing := 0.0
var _prev_hspeed := 0.0
var _foot_idx := [-1, -1]
var _foot_low := [true, true]
var _foot_rest_y := 0.09
var _step_cool := 0.0
var _talk_time := 0.0


func _ready() -> void:
	collision_layer = 2
	collision_mask = 1
	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.23
	cap.height = 1.64
	col.shape = cap
	col.position.y = 0.82
	add_child(col)
	floor_snap_length = 0.3
	floor_max_angle = deg_to_rad(50.0)
	floor_constant_speed = true
	floor_block_on_wall = true
	safe_margin = 0.02

	pivot = Node3D.new()
	add_child(pivot)
	model = (load("res://assets/character/player.glb") as PackedScene).instantiate()
	pivot.add_child(model)
	for n in model.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		meshes.append(mi)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	anim_player = model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	for n in model.find_children("*", "Skeleton3D", true, false):
		skeleton = n
	if skeleton:
		_foot_idx = [skeleton.find_bone("ball_l"), skeleton.find_bone("ball_r")]
		if _foot_idx[0] >= 0:
			_foot_rest_y = skeleton.get_bone_global_rest(_foot_idx[0]).origin.y
	_setup_animations()


# ---------------------------------------------------------------- анимации
func _anim(name: String, offset := 0.0) -> AnimationNodeAnimation:
	var a := AnimationNodeAnimation.new()
	a.animation = name
	if offset > 0.0 and anim_player.has_animation(name):
		a.use_custom_timeline = true
		a.start_offset = offset
		a.timeline_length = anim_player.get_animation(name).length - offset
		a.stretch_time_scale = false
	return a


func _tr(sm: AnimationNodeStateMachine, from: String, to: String, xfade: float, auto := false) -> void:
	var t := AnimationNodeStateMachineTransition.new()
	t.xfade_time = xfade
	t.xfade_curve = Curve.new()
	t.xfade_curve.add_point(Vector2(0, 0), 0, 0)
	t.xfade_curve.add_point(Vector2(1, 1), 0, 0)
	if auto:
		t.advance_mode = AnimationNodeStateMachineTransition.ADVANCE_MODE_AUTO
	sm.add_transition(from, to, t)


func _setup_animations() -> void:
	for n in ["idle", "idle_talk", "walk", "walk_casual", "run", "sprint", "fall", "dance", "crouch_idle", "crouch_walk"]:
		if anim_player.has_animation(n):
			anim_player.get_animation(n).loop_mode = Animation.LOOP_LINEAR
	for n in ["jump_start", "land", "interact"]:
		if anim_player.has_animation(n):
			anim_player.get_animation(n).loop_mode = Animation.LOOP_NONE

	var sm := AnimationNodeStateMachine.new()
	var bt := AnimationNodeBlendTree.new()
	var bs := AnimationNodeBlendSpace1D.new()
	bs.min_space = 0.0
	bs.max_space = RUN_SPEED
	bs.add_blend_point(_anim("idle"), 0.0, -1, &"idle")
	bs.add_blend_point(_anim("walk"), WALK_SPEED, -1, &"walk")
	bs.add_blend_point(_anim("run"), RUN_SPEED, -1, &"run")
	bs.sync = true
	bt.add_node("bs", bs, Vector2(0, 0))
	var ts := AnimationNodeTimeScale.new()
	bt.add_node("ts", ts, Vector2(200, 0))
	bt.connect_node("ts", 0, "bs")
	bt.connect_node("output", 0, "ts")

	sm.add_node("loco", bt)
	sm.add_node("jump", _anim("jump_start"))
	sm.add_node("fall", _anim("fall"))
	sm.add_node("land", _anim("land", 0.04))
	sm.add_node("talk", _anim("idle_talk"))
	_tr(sm, "Start", "loco", 0.0, true)
	_tr(sm, "loco", "jump", 0.16)
	_tr(sm, "loco", "fall", 0.35)
	_tr(sm, "jump", "fall", 0.4)
	_tr(sm, "jump", "land", 0.08)
	_tr(sm, "fall", "land", 0.07)
	_tr(sm, "land", "loco", 0.35)
	_tr(sm, "land", "jump", 0.12)
	_tr(sm, "loco", "talk", 0.7)
	_tr(sm, "talk", "loco", 0.45)
	_tr(sm, "talk", "jump", 0.16)
	_tr(sm, "talk", "fall", 0.3)

	tree = AnimationTree.new()
	add_child(tree)
	tree.anim_player = tree.get_path_to(anim_player)
	tree.tree_root = sm
	tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS
	tree.active = true
	playback = tree.get("parameters/playback")


func set_first_person(on: bool) -> void:
	first_person = on
	for mi in meshes:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if on \
			else GeometryInstance3D.SHADOW_CASTING_SETTING_ON


func teleport(pos: Vector3, yaw: float) -> void:
	global_position = pos
	velocity = Vector3.ZERO
	facing = yaw
	_prev_facing = yaw
	model.rotation.y = facing
	reset_physics_interpolation()


func try_jump() -> void:
	if not controls_enabled or jump_timer >= 0.0 or not is_on_floor():
		return
	var cur := playback.get_current_node()
	if cur == "jump" or cur == "fall":
		return
	jump_timer = JUMP_DELAY
	jump_elapsed = 0.0
	playback.travel("jump")


# ---------------------------------------------------------------- физика
func _physics_process(delta: float) -> void:
	var on_floor := is_on_floor()
	if not on_floor:
		velocity.y -= GRAVITY * delta
		air_time += delta
		fall_speed = maxf(fall_speed, -velocity.y)

	var inp := move_input if controls_enabled else Vector2.ZERO
	var mag := clampf(inp.length(), 0.0, 1.0)
	var target_speed := 0.0
	if mag > 0.06:
		if sprint:
			target_speed = RUN_SPEED * clampf(mag / 0.6, 0.0, 1.0)
		elif mag <= 0.85:
			target_speed = WALK_SPEED * clampf(mag / 0.6, 0.4, 1.0)
		else:
			target_speed = lerpf(WALK_SPEED, RUN_SPEED, (mag - 0.85) / 0.15)
	var dir := Vector3(inp.x, 0.0, -inp.y).rotated(Vector3.UP, cam_yaw)
	if dir.length_squared() > 0.0001:
		dir = dir.normalized()
	# во время приседания перед прыжком и в момент приземления — притормаживаем
	var cur := playback.get_current_node()
	if cur == "land" and playback.get_current_play_position() < 0.25 and fall_speed > 0.0:
		target_speed *= 0.4
	var target_vel := dir * target_speed
	var hv := Vector3(velocity.x, 0.0, velocity.z)
	var accel := (ACCEL_GROUND if target_vel.length() > hv.length() else DECEL_GROUND) if on_floor else ACCEL_AIR
	hv = hv.lerp(target_vel, 1.0 - exp(-accel * delta))
	velocity.x = hv.x
	velocity.z = hv.z

	if jump_timer >= 0.0:
		jump_timer -= delta
		if jump_timer < 0.0 and is_on_floor():
			velocity.y = JUMP_VELOCITY
			floor_snap_length = 0.0
			air_time = 0.0
			fall_speed = 0.0
			jumped.emit()
	if cur == "jump":
		jump_elapsed += delta

	move_and_slide()

	var now_floor := is_on_floor()
	if now_floor and not was_on_floor:
		if air_time > 0.2:
			playback.travel("land")
			landed.emit(fall_speed)
		elif cur in ["jump", "fall"]:
			playback.travel("loco")
		air_time = 0.0
		floor_snap_length = 0.3
	elif not now_floor and air_time > 0.25:
		if cur == "loco" or cur == "talk" or (cur == "jump" and jump_elapsed > 0.75):
			playback.travel("fall")
	if now_floor and cur != "land":
		fall_speed = 0.0
	was_on_floor = now_floor

	# поворот модели
	speed = hv.length()
	if first_person:
		facing = cam_yaw + PI
	elif speed > 0.1:
		var turn_rate := TURN_SPEED * (0.7 if speed > 2.5 else 1.0)
		facing = lerp_angle(facing, atan2(hv.x, hv.z), 1.0 - exp(-turn_rate * delta))
	model.rotation.y = facing

	# наклон корпуса: в поворот (крен) и вперёд при разгоне / назад при торможении
	var yaw_rate := wrapf(facing - _prev_facing, -PI, PI) / maxf(delta, 0.0001)
	var acc := (speed - _prev_hspeed) / maxf(delta, 0.0001)
	_prev_facing = facing
	_prev_hspeed = speed
	var want := Vector2(clampf(yaw_rate * speed * 0.035, -0.16, 0.16), clampf(acc * 0.018, -0.07, 0.09)) if now_floor else Vector2.ZERO
	if first_person:
		want = Vector2.ZERO
	lean = lean.lerp(want, 1.0 - exp(-6.0 * delta))
	pivot.basis = Basis(Vector3.UP, facing) * Basis(Vector3.FORWARD, lean.x) * Basis(Vector3.RIGHT, lean.y) * Basis(Vector3.UP, -facing)

	# локомоция: позиция в blend space + темп шага, чтобы стопы не скользили
	tree.set("parameters/loco/bs/blend_position", speed)
	var ts := 1.0
	if speed <= WALK_SPEED:
		ts = lerpf(1.0, WALK_SPEED / WALK_NATURAL, clampf(speed / WALK_SPEED, 0.0, 1.0))
	else:
		var k := clampf((speed - WALK_SPEED) / (RUN_SPEED - WALK_SPEED), 0.0, 1.0)
		ts = lerpf(WALK_SPEED / WALK_NATURAL, 1.0, k)
		if speed > RUN_SPEED:
			ts = speed / RUN_SPEED
	tree.set("parameters/loco/ts/scale", ts)

	# шаги — по фактическому касанию пола носком стопы
	_step_cool -= delta
	if skeleton and _foot_idx[0] >= 0 and now_floor and speed > 0.3 and cur == "loco":
		for i in 2:
			var y := skeleton.get_bone_global_pose(_foot_idx[i]).origin.y
			if _foot_low[i] and y > _foot_rest_y + 0.05:
				_foot_low[i] = false
			elif not _foot_low[i] and y < _foot_rest_y + 0.018:
				_foot_low[i] = true
				if _step_cool <= 0.0:
					_step_cool = 0.16
					stepped.emit(speed > 2.4)
	else:
		_foot_low = [true, true]

	# idle-паузы: изредка «разговор» с жестами
	if cur == "loco" and speed < 0.08 and now_floor and controls_enabled:
		idle_timer += delta
		if idle_timer > idle_next:
			idle_timer = 0.0
			idle_next = randf_range(9.0, 16.0)
			_talk_time = 0.0
			playback.travel("talk")
	else:
		idle_timer = 0.0
	if cur == "talk":
		_talk_time += delta
		var alen := anim_player.get_animation("idle_talk").length
		if speed > 0.15 or _talk_time > alen * 2.0 - 0.45:
			playback.travel("loco")
	elif cur == "land":
		if speed > 0.8 and playback.get_current_play_position() > 0.18:
			playback.travel("loco")
		elif playback.get_current_play_position() > 0.75:
			playback.travel("loco")
