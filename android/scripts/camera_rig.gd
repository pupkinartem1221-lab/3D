extends Node3D
## Камера: от третьего лица (SpringArm с коллизией стен), от первого лица (покачивание головы), вид сверху.

enum Mode { THIRD, FIRST, TOP, ORBIT }

var target = null  # Player
var mode: Mode = Mode.ORBIT
var yaw := 0.0
var pitch := -0.28
var dist := 2.5
var top_dist := 7.5
var world_scale := 1.0
var fov_base := 70.0
var head_bob := true

var pitch_node: Node3D
var arm: SpringArm3D
var cam: Camera3D
var torch: SpotLight3D

var _bob_phase := 0.0
var _bob_amount := 0.0
var _land_kick := 0.0
var _orbit_t := 0.0


func _ready() -> void:
	pitch_node = Node3D.new()
	add_child(pitch_node)
	arm = SpringArm3D.new()
	var sph := SphereShape3D.new()
	sph.radius = 0.16
	arm.shape = sph
	arm.margin = 0.06
	arm.collision_mask = 1
	arm.spring_length = dist
	pitch_node.add_child(arm)
	cam = Camera3D.new()
	cam.near = 0.04
	cam.far = 120.0
	cam.fov = fov_base
	arm.add_child(cam)
	cam.current = true

	# фонарик (используется, когда свет выключен)
	torch = SpotLight3D.new()
	torch.light_color = Color(1.0, 0.93, 0.82)
	torch.light_energy = 9.0
	torch.spot_range = 22.0
	torch.spot_angle = 30.0
	torch.spot_angle_attenuation = 0.8
	torch.spot_attenuation = 1.2
	torch.shadow_enabled = true
	torch.shadow_bias = 0.04
	torch.light_projector = _make_torch_cookie()
	torch.visible = false
	cam.add_child(torch)


func _make_torch_cookie() -> Texture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.25, 0.42, 0.55, 0.85, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1), Color(0.95, 0.95, 0.95), Color(1, 1, 1), Color(0.62, 0.62, 0.62),
		Color(0.22, 0.22, 0.22), Color(0, 0, 0)])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 256
	t.height = 256
	return t


func set_mode(m: Mode) -> void:
	if m == mode:
		return
	if mode == Mode.TOP and m != Mode.TOP:
		pitch = -0.25
	mode = m
	match mode:
		Mode.FIRST:
			pitch = clampf(pitch, -1.35, 1.25)
		Mode.TOP:
			pitch = clampf(pitch, -1.45, -0.75)
			if pitch > -0.8:
				pitch = -1.05
		_:
			pitch = clampf(pitch, -1.2, 0.45)
	arm.collision_mask = 0 if mode == Mode.TOP else 1


func look(delta_yaw: float, delta_pitch: float) -> void:
	yaw -= delta_yaw
	pitch -= delta_pitch
	match mode:
		Mode.FIRST:
			pitch = clampf(pitch, -1.35, 1.25)
		Mode.TOP:
			pitch = clampf(pitch, -1.45, -0.75)
		_:
			pitch = clampf(pitch, -1.2, 0.45)


func zoom(factor: float) -> void:
	if mode == Mode.TOP:
		top_dist = clampf(top_dist * factor, 3.0, 11.0 * world_scale)
	elif mode == Mode.THIRD:
		dist = clampf(dist * factor, 1.2, 4.5)


func land_kick(strength: float) -> void:
	_land_kick = clampf(strength * 0.012, 0.0, 0.08)


func _process(delta: float) -> void:
	if target == null:
		return
	var tp: Vector3 = target.get_global_transform_interpolated().origin
	var spd: float = target.speed
	var k := 1.0 - exp(-16.0 * delta)
	_land_kick = move_toward(_land_kick, 0.0, delta * 0.35)
	match mode:
		Mode.THIRD, Mode.ORBIT:
			var desired: Vector3 = tp + Vector3(0, 1.55 - _land_kick, 0)
			global_position = global_position.lerp(desired, k) if global_position.distance_to(desired) < 2.0 else desired
			var want := dist if mode == Mode.THIRD else 3.2
			arm.spring_length = lerpf(arm.spring_length, want, 1.0 - exp(-6.0 * delta))
			arm.position = arm.position.lerp(Vector3(0.28, 0, 0) if mode == Mode.THIRD else Vector3.ZERO, k)
			if mode == Mode.ORBIT:
				_orbit_t += delta
				yaw += delta * 0.12
				pitch = lerpf(pitch, -0.22 + sin(_orbit_t * 0.3) * 0.06, 1.0 - exp(-2.0 * delta))
		Mode.FIRST:
			var on_floor: bool = target.is_on_floor()
			var amt := clampf(spd / 4.0, 0.0, 1.0) if (on_floor and head_bob) else 0.0
			_bob_amount = lerpf(_bob_amount, amt, 1.0 - exp(-8.0 * delta))
			_bob_phase += delta * lerpf(6.5, 10.5, clampf((spd - 1.5) / 2.5, 0.0, 1.0)) * (1.0 if spd > 0.2 else 0.0)
			var bob := Vector3(cos(_bob_phase * 0.5) * 0.035, -absf(sin(_bob_phase * 0.5)) * 0.055, 0) * _bob_amount
			var fwd := Vector3(-sin(yaw), 0, -cos(yaw)) * 0.12
			global_position = tp + Vector3(0, target.EYE_HEIGHT - _land_kick, 0) + fwd + bob.rotated(Vector3.UP, yaw)
			arm.spring_length = 0.0
			arm.position = Vector3.ZERO
		Mode.TOP:
			global_position = global_position.lerp(tp + Vector3(0, 0.6, 0), k)
			arm.spring_length = lerpf(arm.spring_length, top_dist, 1.0 - exp(-6.0 * delta))
			arm.position = arm.position.lerp(Vector3.ZERO, k)
	rotation = Vector3(0, yaw, 0)
	pitch_node.rotation = Vector3(pitch, 0, 0)
	var fov_target := fov_base + (7.0 if spd > 3.0 and mode != Mode.TOP else 0.0)
	cam.fov = lerpf(cam.fov, fov_target, 1.0 - exp(-4.0 * delta))
	# фонарик: из головы/груди персонажа в сторону взгляда
	torch.position = Vector3(0.16, -0.2, -0.1) if mode == Mode.FIRST else Vector3(0.22, 0.12, 0.0)
	torch.rotation = Vector3(0.0, 0.0, 0.0) if mode != Mode.TOP else Vector3(0.0, 0.0, 0.0)
	torch.spot_angle = 52.0 if mode == Mode.TOP else 34.0
