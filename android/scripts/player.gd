extends CharacterBody3D
## Реалистичный персонаж: физика CharacterBody3D + AnimationTree
## (смешивание покой/ходьба/бег, прыжок с подготовкой, падение, приземление, случайные idle)

signal stepped(running: bool)
signal landed(strength: float)
signal jumped

const WALK_SPEED := 1.5
const RUN_SPEED := 4.0
const JUMP_VELOCITY := 4.0
const GRAVITY := 11.0
const ACCEL_GROUND := 10.0
const ACCEL_AIR := 2.0
const TURN_SPEED := 11.0
const JUMP_DELAY := 0.2        # приседание перед отрывом от пола
const EYE_HEIGHT := 1.6

## x — вправо, y — вперёд, длина 0..1
var move_input := Vector2.ZERO
var sprint := false
var cam_yaw := 0.0
var first_person := false
var controls_enabled := false

var model: Node3D
var anim_player: AnimationPlayer
var tree: AnimationTree
var playback: AnimationNodeStateMachinePlayback
var meshes: Array[MeshInstance3D] = []

var facing := 0.0
var speed := 0.0
var air_time := 0.0
var jump_timer := -1.0
var jump_elapsed := 0.0
var was_on_floor := true
var idle_timer := 0.0
var step_dist := 0.0
var fall_speed := 0.0


func _ready() -> void:
	collision_layer = 2
	collision_mask = 1
	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.24
	cap.height = 1.72
	col.shape = cap
	col.position.y = 0.86
	add_child(col)
	floor_snap_length = 0.3
	floor_max_angle = deg_to_rad(50.0)
	floor_constant_speed = true
	floor_block_on_wall = true
	safe_margin = 0.02

	model = (load("res://assets/character/player.glb") as PackedScene).instantiate()
	add_child(model)
	for n in model.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		meshes.append(mi)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	anim_player = model.find_child("AnimationPlayer", true, false) as AnimationPlayer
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
	if auto:
		t.advance_mode = AnimationNodeStateMachineTransition.ADVANCE_MODE_AUTO
	sm.add_transition(from, to, t)


func _setup_animations() -> void:
	for n in ["idle", "idle_breathe", "idle_fidget", "idle_look", "walk", "run", "fall",
			"walk_back", "strafe_left", "strafe_right"]:
		if anim_player.has_animation(n):
			anim_player.get_animation(n).loop_mode = Animation.LOOP_LINEAR
	for n in ["jump", "land"]:
		if anim_player.has_animation(n):
			anim_player.get_animation(n).loop_mode = Animation.LOOP_NONE

	var sm := AnimationNodeStateMachine.new()
	var bt := AnimationNodeBlendTree.new()
	var bs := AnimationNodeBlendSpace1D.new()
	bs.min_space = 0.0
	bs.max_space = RUN_SPEED
	bs.add_blend_point(_anim("idle_breathe"), 0.0, -1, &"idle")
	bs.add_blend_point(_anim("walk"), WALK_SPEED, -1, &"walk")
	bs.add_blend_point(_anim("run"), RUN_SPEED, -1, &"run")
	bs.sync = true
	bt.add_node("bs", bs, Vector2(0, 0))
	var ts := AnimationNodeTimeScale.new()
	bt.add_node("ts", ts, Vector2(200, 0))
	bt.connect_node("ts", 0, "bs")
	bt.connect_node("output", 0, "ts")

	sm.add_node("loco", bt)
	sm.add_node("jump", _anim("jump", 0.45))
	sm.add_node("fall", _anim("fall"))
	sm.add_node("land", _anim("land", 0.18))
	sm.add_node("look", _anim("idle_look"))
	sm.add_node("fidget", _anim("idle_fidget"))
	_tr(sm, "Start", "loco", 0.0, true)
	_tr(sm, "loco", "jump", 0.12)
	_tr(sm, "loco", "fall", 0.3)
	_tr(sm, "jump", "fall", 0.35)
	_tr(sm, "jump", "land", 0.1)
	_tr(sm, "fall", "land", 0.08)
	_tr(sm, "land", "loco", 0.3)
	_tr(sm, "land", "jump", 0.1)
	_tr(sm, "loco", "look", 0.6)
	_tr(sm, "loco", "fidget", 0.6)
	_tr(sm, "look", "loco", 0.5)
	_tr(sm, "fidget", "loco", 0.5)

	tree = AnimationTree.new()
	add_child(tree)
	tree.anim_player = tree.get_path_to(anim_player)
	tree.tree_root = sm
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
		elif mag <= 0.82:
			target_speed = WALK_SPEED * clampf(mag / 0.6, 0.35, 1.0)
		else:
			target_speed = lerpf(WALK_SPEED, RUN_SPEED, (mag - 0.82) / 0.18)
	var dir := Vector3(inp.x, 0.0, -inp.y).rotated(Vector3.UP, cam_yaw)
	if dir.length_squared() > 0.0001:
		dir = dir.normalized()
	var target_vel := dir * target_speed
	var hv := Vector3(velocity.x, 0.0, velocity.z)
	var accel := ACCEL_GROUND if on_floor else ACCEL_AIR
	hv = hv.lerp(target_vel, 1.0 - exp(-accel * delta))
	velocity.x = hv.x
	velocity.z = hv.z

	if jump_timer >= 0.0:
		jump_timer -= delta
		if jump_timer < 0.0:
			if is_on_floor():
				velocity.y = JUMP_VELOCITY
				floor_snap_length = 0.0
				air_time = 0.0
				fall_speed = 0.0
				jumped.emit()
	if playback.get_current_node() == "jump":
		jump_elapsed += delta

	move_and_slide()

	var now_floor := is_on_floor()
	if now_floor and not was_on_floor:
		if air_time > 0.22:
			playback.travel("land")
			landed.emit(fall_speed)
		elif playback.get_current_node() in ["jump", "fall"]:
			playback.travel("loco")
		air_time = 0.0
		fall_speed = 0.0
		floor_snap_length = 0.3
	elif not now_floor and air_time > 0.25:
		var cur := playback.get_current_node()
		if cur == "loco" or cur == "look" or cur == "fidget" or (cur == "jump" and jump_elapsed > 0.55):
			playback.travel("fall")
	was_on_floor = now_floor

	# поворот модели
	speed = hv.length()
	if first_person:
		facing = cam_yaw + PI
	elif speed > 0.12:
		facing = lerp_angle(facing, atan2(hv.x, hv.z), 1.0 - exp(-TURN_SPEED * delta))
	model.rotation.y = facing

	# локомоция
	tree.set("parameters/loco/bs/blend_position", speed)
	var ts := 1.0
	if speed > RUN_SPEED:
		ts = speed / RUN_SPEED
	tree.set("parameters/loco/ts/scale", ts)

	# шаги
	if now_floor and speed > 0.35:
		var t := clampf((speed - WALK_SPEED) / (RUN_SPEED - WALK_SPEED), 0.0, 1.0)
		step_dist += speed * delta
		if step_dist > lerpf(0.74, 1.42, t):
			step_dist = 0.0
			stepped.emit(t > 0.4)
	else:
		step_dist = 0.45

	# состояния idle/приземление
	var cur := playback.get_current_node()
	if cur == "loco" and speed < 0.1 and now_floor and controls_enabled:
		idle_timer += delta
		if idle_timer > 10.0:
			idle_timer = 0.0
			playback.travel("look" if randf() < 0.5 else "fidget")
	else:
		idle_timer = 0.0
	if cur == "look" or cur == "fidget":
		var alen := anim_player.get_animation("idle_look" if cur == "look" else "idle_fidget").length
		if speed > 0.15 or playback.get_current_play_position() > alen - 0.6:
			playback.travel("loco")
	elif cur == "land":
		if speed > 0.6 or playback.get_current_play_position() > 0.62:
			playback.travel("loco")
