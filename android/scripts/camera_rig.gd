extends Node3D
## Камера: от третьего лица, от первого лица (покачивание головы), «с высоты» и кинематографическая.
## Камера НИКОГДА не выходит за пределы квартиры:
##  1) sweep-тест сферой по коллизии скана (стены, мебель);
##  2) маска внутренней области квартиры (nav.json) — камера не может оказаться за стеной даже там,
##     где в скане дыры;
##  3) ограничение по высоте потолка и пола.

enum Mode { THIRD, FIRST, TOP, ORBIT, CINEMATIC }

const CAM_RADIUS := 0.14
const WALL_MARGIN := 0.16      # м — минимальный отступ от границы комнаты

var target = null  # Player
var mode: Mode = Mode.ORBIT
var yaw := 0.0
var pitch := -0.28
var dist := 2.3
var top_dist := 7.0
var world_scale := 1.0
var ceiling := 2.78
var fov_base := 70.0
var head_bob := true
var exclude: Array[RID] = []

var pitch_node: Node3D
var cam: Camera3D
var torch: SpotLight3D
var cur_len := 2.0
var shoulder := 0.0

# маска комнаты
var _nav := PackedByteArray()
var _nx0 := 0.0
var _nz0 := 0.0
var _ncell := 0.05
var _nw := 0
var _nh := 0

var _bob_phase := 0.0
var _bob_amount := 0.0
var _land_kick := 0.0
var _orbit_t := 0.0
# кинематографическая камера
var cine_pos := Vector3.ZERO
var cine_look := Vector3.ZERO
var cine_fov := 55.0


func _ready() -> void:
	pitch_node = Node3D.new()
	add_child(pitch_node)
	cam = Camera3D.new()
	cam.near = 0.03
	cam.far = 120.0
	cam.fov = fov_base
	add_child(cam)
	cam.current = true
	cam.top_level = true

	torch = SpotLight3D.new()
	torch.light_color = Color(1.0, 0.93, 0.82)
	torch.light_energy = 9.0
	torch.spot_range = 22.0
	torch.spot_angle = 34.0
	torch.spot_angle_attenuation = 0.8
	torch.spot_attenuation = 1.2
	torch.shadow_enabled = true
	torch.shadow_bias = 0.06
	torch.shadow_normal_bias = 1.5
	torch.light_projector = _make_torch_cookie()
	torch.visible = false
	cam.add_child(torch)
	_load_nav()


func _load_nav() -> void:
	var j = JSON.parse_string(FileAccess.get_file_as_string("res://assets/room/nav.json"))
	if j == null:
		return
	_nx0 = j["x0"]
	_nz0 = j["z0"]
	_ncell = j["cell"]
	_nw = int(j["w"])
	_nh = int(j["h"])
	ceiling = j["ceiling"]
	_nav = Marshalls.base64_to_raw(j["data"])


## Внутри ли квартиры точка (мировые координаты) с отступом от границы
func inside(p: Vector3, margin := WALL_MARGIN) -> bool:
	if _nav.is_empty():
		return true
	var s := world_scale
	for o: Vector2 in [Vector2.ZERO, Vector2(margin, 0), Vector2(-margin, 0), Vector2(0, margin), Vector2(0, -margin)]:
		var x := (p.x + o.x) / s
		var z := (p.z + o.y) / s
		var ix := int(floor((x - _nx0) / _ncell))
		var iz := int(floor((z - _nz0) / _ncell))
		if ix < 0 or iz < 0 or ix >= _nw or iz >= _nh:
			return false
		if (_nav[iz * _nw + ix] & 4) == 0:
			return false
	return true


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
	if m == Mode.TOP:
		pitch = -1.0
	mode = m
	_clamp_pitch()


func _clamp_pitch() -> void:
	match mode:
		Mode.FIRST:
			pitch = clampf(pitch, -1.35, 1.25)
		Mode.TOP:
			pitch = clampf(pitch, -1.45, -0.6)
		_:
			pitch = clampf(pitch, -1.2, 0.45)


func look(delta_yaw: float, delta_pitch: float) -> void:
	yaw -= delta_yaw
	pitch -= delta_pitch
	_clamp_pitch()


func zoom(factor: float) -> void:
	if mode == Mode.TOP:
		top_dist = clampf(top_dist * factor, 2.5, 9.0 * world_scale)
	elif mode == Mode.THIRD:
		dist = clampf(dist * factor, 1.1, 4.0)


func land_kick(strength: float) -> void:
	_land_kick = clampf(strength * 0.012, 0.0, 0.08)


## Максимальная безопасная длина «штанги» камеры от origin вдоль dir
func _safe_length(origin: Vector3, dir: Vector3, want: float) -> float:
	var len := want
	# 1) физика скана: sweep сферой
	var space := get_world_3d().direct_space_state
	if space:
		var q := PhysicsShapeQueryParameters3D.new()
		var sph := SphereShape3D.new()
		sph.radius = CAM_RADIUS
		q.shape = sph
		q.transform = Transform3D(Basis(), origin)
		q.motion = dir * want
		q.collision_mask = 1
		q.exclude = exclude
		var r := space.cast_motion(q)
		if r.size() == 2:
			len = want * r[0]
	# 2) потолок / пол
	var top := ceiling * world_scale - 0.14
	if dir.y > 0.001:
		len = minf(len, maxf(0.0, (top - origin.y) / dir.y))
	elif dir.y < -0.001:
		len = minf(len, maxf(0.0, (origin.y - 0.12) / -dir.y))
	# 3) маска комнаты: идём вдоль луча, пока точка внутри квартиры
	var stepv := 0.05
	var d := 0.0
	var last_ok := 0.0
	while d <= len:
		if inside(origin + dir * d):
			last_ok = d
		else:
			break
		d += stepv
	if d <= len:
		len = last_ok
	return maxf(len, 0.0)


func _process(delta: float) -> void:
	if target == null:
		return
	var tp: Vector3 = target.get_global_transform_interpolated().origin
	var spd: float = target.speed
	var k := 1.0 - exp(-16.0 * delta)
	_land_kick = move_toward(_land_kick, 0.0, delta * 0.35)
	rotation = Vector3(0, yaw, 0)
	pitch_node.rotation = Vector3(pitch, 0, 0)
	var back: Vector3 = (Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)) * Vector3(0, 0, 1)
	var right := Basis(Vector3.UP, yaw) * Vector3.RIGHT
	var cam_pos := Vector3.ZERO
	var look_at_pt := Vector3.ZERO
	var fov_target := fov_base

	match mode:
		Mode.THIRD, Mode.ORBIT:
			var desired := tp + Vector3(0, 1.48 - _land_kick, 0)
			global_position = global_position.lerp(desired, k) if global_position.distance_to(desired) < 2.0 else desired
			if mode == Mode.ORBIT:
				_orbit_t += delta
				yaw += delta * 0.1
				pitch = lerpf(pitch, -0.2 + sin(_orbit_t * 0.3) * 0.06, 1.0 - exp(-2.0 * delta))
			shoulder = lerpf(shoulder, 0.3 if mode == Mode.THIRD else 0.0, k)
			var pivot := global_position
			# плечо: не уводить pivot в стену
			var sh := _safe_length(pivot, right, shoulder + 0.1) - 0.1
			pivot += right * clampf(sh, 0.0, shoulder)
			var want := dist if mode == Mode.THIRD else 3.0
			var safe := _safe_length(pivot, back, want)
			cur_len = safe if safe < cur_len else lerpf(cur_len, safe, 1.0 - exp(-4.0 * delta))
			cam_pos = pivot + back * cur_len
			look_at_pt = pivot
			# очень близко к персонажу — делаем его полупрозрачным не нужно: подтягиваем камеру выше
			if cur_len < 0.6:
				cam_pos.y += (0.6 - cur_len) * 0.35
		Mode.FIRST:
			var on_floor: bool = target.is_on_floor()
			var amt := clampf(spd / 4.0, 0.0, 1.0) if (on_floor and head_bob) else 0.0
			_bob_amount = lerpf(_bob_amount, amt, 1.0 - exp(-8.0 * delta))
			_bob_phase += delta * lerpf(6.5, 10.5, clampf((spd - 1.25) / 3.0, 0.0, 1.0)) * (1.0 if spd > 0.2 else 0.0)
			var bob := Vector3(cos(_bob_phase * 0.5) * 0.03, -absf(sin(_bob_phase * 0.5)) * 0.05, 0) * _bob_amount
			var fwd := Vector3(-sin(yaw), 0, -cos(yaw)) * 0.1
			global_position = tp + Vector3(0, target.EYE_HEIGHT - _land_kick, 0) + fwd + bob.rotated(Vector3.UP, yaw)
			cam_pos = global_position
			look_at_pt = cam_pos - back
			cur_len = 0.0
		Mode.TOP:
			global_position = global_position.lerp(tp + Vector3(0, 0.8, 0), k)
			var safe := _safe_length(global_position, back, top_dist)
			cur_len = safe if safe < cur_len else lerpf(cur_len, safe, 1.0 - exp(-4.0 * delta))
			cam_pos = global_position + back * cur_len
			look_at_pt = global_position
			fov_target = fov_base + 8.0
		Mode.CINEMATIC:
			cam_pos = cine_pos
			look_at_pt = cine_look
			fov_target = cine_fov

	if mode != Mode.TOP and mode != Mode.CINEMATIC and spd > 3.0:
		fov_target += 6.0
	cam.fov = lerpf(cam.fov, fov_target, 1.0 - exp(-(10.0 if mode == Mode.CINEMATIC else 4.0) * delta))
	var xf := Transform3D(Basis(), cam_pos)
	if cam_pos.distance_to(look_at_pt) > 0.001:
		xf = xf.looking_at(look_at_pt, Vector3.UP)
	cam.global_transform = xf
	torch.position = Vector3(0.16, -0.2, -0.1) if mode == Mode.FIRST else Vector3(0.22, 0.1, 0.0)
	torch.spot_angle = 52.0 if mode == Mode.TOP else 34.0
