extends Node3D
## Квартира 3D — точка входа. Собирает сцену: окружение, свет, квартиру, физику,
## персонажа, камеру, звук, управление и интерфейс.

const PlayerScript := preload("res://scripts/player.gd")
const CameraRig := preload("res://scripts/camera_rig.gd")
const TouchControls := preload("res://scripts/touch_controls.gd")
const UIScript := preload("res://scripts/ui.gd")

var env: Environment
var sun: DirectionalLight3D
var room_root: Node3D
var room_meshes: Array[MeshInstance3D] = []
var upper_meshes: Array[MeshInstance3D] = []
var room_mats: Array[ShaderMaterial] = []
var room_faces := PackedVector3Array()
var room_body: StaticBody3D
var meta := {}
var player
var rig
var touch
var ui
var steps: Array[AudioStream] = []
var step_player: AudioStreamPlayer3D
var fx_player: AudioStreamPlayer3D
var amb_player: AudioStreamPlayer
var snd_land: AudioStream
var snd_jump: AudioStream
var snd_switch: AudioStream

var playing := false
var current_scale := -1.0
var current_quality := -1
var current_lights := -1
var autotest := false


const LOAD_PATHS := ["res://assets/room/room.gltf", "res://assets/character/player.glb"]
const CINE_LEN := 10.6

var music_load: AudioStreamPlayer
var music_cine: AudioStreamPlayer
var cine_t := -1.0
var cine_keys: Array = []
var _loaded := false
var _intro_started := false
var _load_t := 0.0


func _ready() -> void:
	autotest = OS.get_cmdline_user_args().has("--autotest")
	_setup_input_map()
	ui = UIScript.new()
	add_child(ui)
	ui.play_pressed.connect(_on_play)
	ui.quit_pressed.connect(func(): get_tree().quit())
	ui.skip_pressed.connect(_skip_cinematic)
	ui.replay_intro_pressed.connect(_replay_intro)
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(Settings.volume, 0.0001)))
	music_load = AudioStreamPlayer.new()
	var ml := load("res://assets/audio/intro_load.wav") as AudioStreamWAV
	ml.loop_mode = AudioStreamWAV.LOOP_FORWARD
	ml.loop_begin = 0
	ml.loop_end = int(ml.get_length() * ml.mix_rate)
	music_load.stream = ml
	music_load.volume_db = -4.0
	add_child(music_load)
	music_cine = AudioStreamPlayer.new()
	music_cine.stream = load("res://assets/audio/intro_cine.wav")
	add_child(music_cine)
	music_load.play()
	# фоновая (поточная) загрузка тяжёлых ресурсов — заставка в это время анимируется
	for path in LOAD_PATHS:
		ResourceLoader.load_threaded_request(path, "", false)


func _poll_loading(delta: float) -> void:
	_load_t += delta
	var total := 0.0
	var done := true
	for path in LOAD_PATHS:
		var prog := []
		var st := ResourceLoader.load_threaded_get_status(path, prog)
		if st == ResourceLoader.THREAD_LOAD_LOADED:
			total += 1.0
		else:
			done = false
			total += float(prog[0]) if prog.size() > 0 else 0.0
			if st == ResourceLoader.THREAD_LOAD_FAILED or st == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
				push_error("load failed: " + path)
	ui.set_progress(minf(total / LOAD_PATHS.size() * 0.85, 0.85))
	if done:
		_loaded = true
		for path in LOAD_PATHS:
			ResourceLoader.load_threaded_get(path)
		_build_world()


func _build_world() -> void:
	if autotest:
		await _shot("00a_loading")
	_setup_environment()
	_load_room()
	_spawn_player()
	_setup_camera()
	_setup_audio()
	var cl := CanvasLayer.new()
	cl.layer = 5
	add_child(cl)
	touch = TouchControls.new()
	cl.add_child(touch)
	touch.look_drag.connect(_on_look_drag)
	touch.zoom.connect(func(f): rig.zoom(f))
	touch.button.connect(_on_touch_button)
	touch.set_visible_controls(false)
	Settings.changed.connect(apply_settings)
	apply_settings()
	_prepare_cinematic()
	rig.set_mode(CameraRig.Mode.CINEMATIC)
	_cine_camera(0.0)
	# прогрев шейдеров за непрозрачной заставкой
	ui.set_progress(0.95)
	for i in 6:
		await get_tree().process_frame
	while _load_t < 3.6:          # дать заставке «раскрыться» даже на быстрых телефонах
		_load_t += get_process_delta_time()
		await get_tree().process_frame
	ui.set_progress(1.0)
	while not ui.progress_done():
		await get_tree().process_frame
	await get_tree().create_timer(0.35).timeout
	_start_cinematic()
	if autotest:
		_run_autotest()


# ------------------------------------------------------------------ кинематографическая заставка
func _prepare_cinematic() -> void:
	var s := current_scale
	var sp: Array = meta["spawn"]
	var spawn := Vector3(sp[0], 0.0, sp[1])
	var head := spawn * s + Vector3(0, 1.0, 0)
	var keys := [
		[Vector3(-2.7, 1.9, -1.85), Vector3(0.6, 0.9, 0.5) * s],
		[Vector3(-1.3, 1.55, -1.85), Vector3(1.6, 0.85, 0.3) * s],
		[Vector3(0.5, 2.2, -1.75), head],
		[Vector3(-0.3, 2.35, -0.55), head + Vector3(0, 0.3, 0)],
	]
	cine_keys = []
	for k in keys:
		var pos: Vector3 = k[0] * s
		if not rig.inside(pos, 0.1):
			pos = _nearest_inside(pos)
		cine_keys.append([pos, k[1]])
	# финальная точка — позиция «орбитальной» камеры за спиной персонажа
	var yaw: float = player.facing + PI
	var pivot: Vector3 = player.global_position + Vector3(0, 1.48, 0)
	var back := (Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, -0.2)) * Vector3(0, 0, 1)
	var l: float = rig._safe_length(pivot, back, 3.0)
	cine_keys.append([pivot + back * l, pivot])


func _nearest_inside(p: Vector3) -> Vector3:
	var c: Vector3 = player.global_position if player else Vector3.ZERO
	for i in 20:
		var q := p.lerp(Vector3(c.x, p.y, c.z), i / 20.0)
		if rig.inside(q, 0.1):
			return q
	return Vector3(c.x, p.y, c.z)


func _catmull(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: float) -> Vector3:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)


func _cine_camera(t: float) -> void:
	var n := cine_keys.size()
	var u := clampf(t / CINE_LEN, 0.0, 1.0)
	u = u * u * (3.0 - 2.0 * u) * 0.35 + u * 0.65         # мягкий старт и финиш
	var f := u * (n - 1)
	var i := mini(int(f), n - 2)
	var lt := f - i
	var P := func(k: int) -> Vector3: return cine_keys[clampi(k, 0, n - 1)][0]
	var L := func(k: int) -> Vector3: return cine_keys[clampi(k, 0, n - 1)][1]
	rig.cine_pos = _catmull(P.call(i - 1), P.call(i), P.call(i + 1), P.call(i + 2), lt)
	rig.cine_look = _catmull(L.call(i - 1), L.call(i), L.call(i + 1), L.call(i + 2), lt)
	rig.cine_fov = lerpf(50.0, 62.0, u)


func _start_cinematic() -> void:
	_intro_started = true
	cine_t = 0.0
	playing = false
	touch.set_visible_controls(false)
	player.controls_enabled = false
	rig.set_mode(CameraRig.Mode.CINEMATIC)
	if ui.loading.visible:
		ui.hide_loading(1.2)
	var tw := create_tween()
	tw.tween_property(music_load, "volume_db", -40.0, 1.6)
	tw.tween_callback(music_load.stop)
	music_cine.volume_db = 0.0
	music_cine.play()
	amb_player.stop()
	ui.start_cinematic()


func _skip_cinematic() -> void:
	if cine_t > 0.6:
		_end_cinematic()


func _end_cinematic() -> void:
	if cine_t < 0.0:
		return
	cine_t = -1.0
	var tw := create_tween()
	tw.tween_property(music_cine, "volume_db", -40.0, 1.4)
	tw.tween_callback(music_cine.stop)
	amb_player.volume_db = -30.0
	amb_player.play()
	create_tween().tween_property(amb_player, "volume_db", -14.0, 2.0)
	ui.end_cinematic()
	# плавный переход к орбитальной камере
	rig.yaw = player.facing + PI
	rig.pitch = -0.2
	rig.cur_len = rig.cine_pos.distance_to(player.global_position + Vector3(0, 1.48, 0))
	rig.global_position = player.global_position + Vector3(0, 1.48, 0)
	rig.set_mode(CameraRig.Mode.ORBIT)
	if ui.in_game:
		ui.show_menu(true)
		get_tree().paused = true
	else:
		ui.show_menu(false)


func _replay_intro() -> void:
	if cine_t >= 0.0:
		return
	get_tree().paused = false
	ui.menu.hide()
	ui.hud.hide()
	_prepare_cinematic()
	_start_cinematic()


# ------------------------------------------------------------------ ввод
func _setup_input_map() -> void:
	var keys := {
		"move_forward": [KEY_W, KEY_UP], "move_back": [KEY_S, KEY_DOWN],
		"move_left": [KEY_A, KEY_LEFT], "move_right": [KEY_D, KEY_RIGHT],
		"jump": [KEY_SPACE], "sprint": [KEY_SHIFT], "camera": [KEY_C],
		"lights": [KEY_L], "pause": [KEY_ESCAPE, KEY_P],
	}
	for action in keys:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		for k in keys[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = k
			InputMap.action_add_event(action, ev)


func _unhandled_input(event: InputEvent) -> void:
	if not playing:
		return
	if event.is_action_pressed("camera"):
		_cycle_camera()
	elif event.is_action_pressed("lights"):
		_toggle_lights()
	elif event.is_action_pressed("pause"):
		_pause()
	elif event.is_action_pressed("jump"):
		player.try_jump()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		# кнопка/жест «Назад» на Android
		if ui == null:
			return
		if ui.settings_panel.visible:
			ui.close_settings()
		elif playing:
			_pause()
		elif ui.in_game:
			_on_play()
		else:
			get_tree().quit()
	elif what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		if playing and not autotest:
			_pause()


func _on_look_drag(rel: Vector2) -> void:
	if not playing:
		return
	var s := 0.0042 * Settings.sensitivity
	var dy := rel.y * s * (-1.0 if Settings.invert_y else 1.0)
	rig.look(rel.x * s, dy)


func _on_touch_button(name: String) -> void:
	match name:
		"jump":
			player.try_jump()
		"camera":
			_cycle_camera()
		"light":
			_toggle_lights()
		"pause":
			_pause()
		"sprint":
			player.sprint = touch.sprint_on


# ------------------------------------------------------------------ окружение и свет
func _setup_environment() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.045, 0.043, 0.055)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(1.0, 0.95, 0.88)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.tonemap_exposure = 1.0
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	sun = DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.96, 0.9)
	sun.light_energy = 1.0
	sun.rotation_degrees = Vector3(-68, 28, 0)
	sun.shadow_enabled = true
	sun.shadow_bias = 0.025
	sun.shadow_normal_bias = 1.2
	sun.shadow_blur = 1.6
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 14.0
	sun.directional_shadow_fade_start = 0.85
	add_child(sun)


# ------------------------------------------------------------------ квартира
func _load_room() -> void:
	meta = JSON.parse_string(FileAccess.get_file_as_string("res://assets/room/room_meta.json"))
	room_root = (load("res://assets/room/room.gltf") as PackedScene).instantiate()
	add_child(room_root)
	var shader := load("res://shaders/room.gdshader") as Shader
	for n in room_root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		room_meshes.append(mi)
		var nm := String(mi.name) + String(mi.get_parent().name)
		if nm.contains("upper"):
			upper_meshes.append(mi)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mesh := mi.mesh
		for s in mesh.get_surface_count():
			var src := mesh.surface_get_material(s)
			var sm := ShaderMaterial.new()
			sm.shader = shader
			if src is BaseMaterial3D:
				sm.set_shader_parameter("albedo_tex", (src as BaseMaterial3D).albedo_texture)
			mi.set_surface_override_material(s, sm)
			room_mats.append(sm)
	# треугольники для коллизии (в системе координат квартиры, масштаб 1)
	var inv := room_root.global_transform.affine_inverse()
	for mi in room_meshes:
		var xf := inv * mi.global_transform
		var f := mi.mesh.get_faces()
		for i in f.size():
			f[i] = xf * f[i]
		room_faces.append_array(f)


func _apply_scale(s: float) -> void:
	current_scale = s
	room_root.scale = Vector3.ONE * s
	if room_body:
		room_body.queue_free()
	room_body = StaticBody3D.new()
	room_body.collision_layer = 1
	room_body.collision_mask = 0
	add_child(room_body)
	# точная коллизия по скану
	var faces := room_faces.duplicate()
	for i in faces.size():
		faces[i] *= s
	var cps := ConcavePolygonShape3D.new()
	cps.backface_collision = true
	cps.set_faces(faces)
	var c := CollisionShape3D.new()
	c.shape = cps
	room_body.add_child(c)
	# страховочный пол (в скане есть дыры)
	var floor_c := CollisionShape3D.new()
	floor_c.shape = WorldBoundaryShape3D.new()
	room_body.add_child(floor_c)
	# невидимые стены по контуру комнаты
	for b in meta["boxes"]:
		var bc := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(b[2] * s, 4.0 * s, b[3] * s)
		bc.shape = box
		bc.position = Vector3((b[0] + b[2] * 0.5) * s, 2.0 * s, (b[1] + b[3] * 0.5) * s)
		room_body.add_child(bc)
	sun.directional_shadow_max_distance = 10.0 + 4.0 * s
	if rig:
		rig.world_scale = s
		rig.top_dist = 6.5 * pow(s, 0.85)
	if player:
		_respawn()


func _respawn() -> void:
	var sp: Array = meta["spawn"]
	var pos := Vector3(sp[0] * current_scale, 0.05, sp[1] * current_scale)
	var yaw := atan2(-pos.x, -pos.z)   # лицом к центру комнаты
	player.teleport(pos, yaw)
	rig.yaw = yaw + PI
	rig.global_position = pos + Vector3(0, 1.55, 0)


# ------------------------------------------------------------------ персонаж и камера
func _spawn_player() -> void:
	player = PlayerScript.new()
	add_child(player)
	player.stepped.connect(_on_step)
	player.landed.connect(_on_land)
	player.jumped.connect(func(): _play_fx(snd_jump, -10.0))


func _setup_camera() -> void:
	rig = CameraRig.new()
	add_child(rig)
	rig.target = player
	rig.exclude.clear()
	rig.exclude.append(player.get_rid())
	rig.world_scale = current_scale


func _set_camera_mode(i: int) -> void:
	var modes := [CameraRig.Mode.THIRD, CameraRig.Mode.FIRST, CameraRig.Mode.TOP]
	if cine_t >= 0.0 or not _intro_started:
		return
	rig.set_mode(modes[i] if playing else CameraRig.Mode.ORBIT)
	player.set_first_person(playing and i == 1)


func _cycle_camera() -> void:
	var i := (Settings.camera_mode + 1) % 3
	Settings.set_value("camera_mode", i)
	ui.toast(["Камера: от третьего лица", "Камера: от первого лица", "Камера: с высоты"][i], 1.2)


# ------------------------------------------------------------------ день / ночь
func _toggle_lights() -> void:
	Settings.set_value("lights_on", not Settings.lights_on)
	_play_fx(snd_switch, -4.0)
	Settings.vibrate(25)
	ui.toast("Свет включён" if Settings.lights_on else "Свет выключен — фонарик включён", 1.6)


func _apply_lights(on: bool) -> void:
	current_lights = 1 if on else 0
	# днём — «солнце» от окон; ночью — слабый холодный лунный свет без теней + фонарик
	sun.visible = true
	sun.light_energy = 1.0 if on else 0.16
	sun.light_color = Color(1.0, 0.96, 0.9) if on else Color(0.55, 0.65, 1.0)
	sun.shadow_enabled = on and current_quality > 0
	env.ambient_light_energy = 0.55 if on else 0.05
	rig.torch.visible = not on
	for m in room_mats:
		m.set_shader_parameter("night_ambient", 0.0)
		m.set_shader_parameter("shadow_strength", 0.42 if on else 0.0)


# ------------------------------------------------------------------ звук
func _setup_audio() -> void:
	for i in 5:
		steps.append(load("res://assets/audio/step_%d.wav" % i))
	snd_land = load("res://assets/audio/land.wav")
	snd_jump = load("res://assets/audio/jump.wav")
	snd_switch = load("res://assets/audio/switch.wav")
	step_player = AudioStreamPlayer3D.new()
	step_player.max_polyphony = 3
	step_player.unit_size = 3.0
	player.add_child(step_player)
	fx_player = AudioStreamPlayer3D.new()
	fx_player.max_polyphony = 3
	fx_player.unit_size = 3.0
	fx_player.position.y = 1.0
	player.add_child(fx_player)
	amb_player = AudioStreamPlayer.new()
	var amb := load("res://assets/audio/ambience.wav") as AudioStreamWAV
	if amb:
		amb.loop_mode = AudioStreamWAV.LOOP_FORWARD
		amb.loop_begin = 0
		amb.loop_end = int(amb.get_length() * amb.mix_rate)
	amb_player.stream = amb
	amb_player.volume_db = -14.0
	add_child(amb_player)
	amb_player.play()


func _on_step(running: bool) -> void:
	step_player.stream = steps[randi() % steps.size()]
	step_player.pitch_scale = randf_range(0.9, 1.12)
	step_player.volume_db = -3.0 if running else -9.0
	step_player.play()


func _on_land(strength: float) -> void:
	_play_fx(snd_land, clampf(-14.0 + strength * 2.5, -14.0, 0.0))
	rig.land_kick(strength)
	if strength > 4.0:
		Settings.vibrate(30)


func _play_fx(s: AudioStream, db: float) -> void:
	fx_player.stream = s
	fx_player.volume_db = db
	fx_player.pitch_scale = randf_range(0.95, 1.05)
	fx_player.play()


# ------------------------------------------------------------------ настройки
func apply_settings() -> void:
	if not is_equal_approx(current_scale, Settings.world_scale):
		_apply_scale(Settings.world_scale)
	if current_quality != Settings.quality:
		_apply_quality(Settings.quality)
	if current_lights != (1 if Settings.lights_on else 0):
		_apply_lights(Settings.lights_on)
	_set_camera_mode(Settings.camera_mode)
	rig.fov_base = Settings.fov
	rig.head_bob = Settings.head_bob
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(Settings.volume, 0.0001)))


func _apply_quality(q: int) -> void:
	current_quality = q
	var vp := get_viewport()
	var mobile := OS.has_feature("mobile")
	match q:
		0:
			vp.scaling_3d_scale = 0.7
			vp.msaa_3d = Viewport.MSAA_DISABLED
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
			sun.shadow_enabled = false
			rig.torch.shadow_enabled = false
		1:
			vp.scaling_3d_scale = 0.85
			vp.msaa_3d = Viewport.MSAA_2X
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
			sun.shadow_enabled = Settings.lights_on
			rig.torch.shadow_enabled = true
			RenderingServer.directional_shadow_atlas_set_size(2048, true)
			RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_LOW)
		2:
			vp.scaling_3d_scale = 1.0
			vp.msaa_3d = Viewport.MSAA_2X
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
			sun.shadow_enabled = Settings.lights_on
			rig.torch.shadow_enabled = true
			RenderingServer.directional_shadow_atlas_set_size(2048 if mobile else 4096, true)
			RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM)
		3:
			vp.scaling_3d_scale = 1.0
			vp.msaa_3d = Viewport.MSAA_4X
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
			sun.shadow_enabled = Settings.lights_on
			rig.torch.shadow_enabled = true
			RenderingServer.directional_shadow_atlas_set_size(4096, true)
			RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_HIGH)


# ------------------------------------------------------------------ игровой цикл
func _on_play() -> void:
	playing = true
	get_tree().paused = false
	ui.hide_menu()
	touch.set_visible_controls(true)
	touch.set_sprint(player.sprint)
	player.controls_enabled = true
	if rig.mode == CameraRig.Mode.ORBIT:
		rig.yaw = player.facing + PI
		rig.pitch = -0.28
	_set_camera_mode(Settings.camera_mode)
	if not ui.in_game:
		ui.show_hint("Левая часть экрана — ходьба · свайп справа — обзор · щипок — зум")


func _pause() -> void:
	playing = false
	player.controls_enabled = false
	touch.set_visible_controls(false)
	ui.show_menu(true)
	get_tree().paused = true


func _process(delta: float) -> void:
	if not _loaded:
		_poll_loading(delta)
		return
	if player == null:
		return
	if cine_t >= 0.0:
		var prev := cine_t
		cine_t += delta
		_cine_camera(cine_t)
		if prev < 7.0 and cine_t >= 7.0 and player.playback:
			player._talk_time = 0.0
			player.playback.travel("talk")
		if cine_t >= CINE_LEN:
			_end_cinematic()
	if playing:
		var kb := Input.get_vector("move_left", "move_right", "move_back", "move_forward")
		var mv: Vector2 = touch.move_vec if touch.move_vec.length() > 0.0 else kb
		player.move_input = mv.limit_length(1.0)
		if kb.length() > 0.0:
			player.sprint = Input.is_action_pressed("sprint") or touch.sprint_on
		player.cam_yaw = rig.yaw
	else:
		player.move_input = Vector2.ZERO


# ------------------------------------------------------------------ автотест (для проверки сборки)
func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var dir := OS.get_environment("AUTOTEST_DIR")
	if dir == "":
		dir = "user://"
	img.save_png(dir.path_join(name + ".png"))
	print("AUTOTEST shot ", name, " fps=", Engine.get_frames_per_second(), " pos=", player.global_position if player else Vector3.ZERO)


func _wait(t: float) -> void:
	await get_tree().create_timer(t, true, false, true).timeout


func _run_autotest() -> void:
	for k in cine_keys:
		print("AUTOTEST cine key ", k[0], " inside=", rig.inside(k[0], 0.05))
	await _wait(0.2)
	await _shot("00_cine_start")
	await _wait(2.2)
	await _shot("01_cine_credit1")
	await _wait(2.6)
	await _shot("02_cine_putin")
	while cine_t >= 0.0 and cine_t < 7.35:
		await get_tree().process_frame
	await _shot("03_cine_title")
	while cine_t >= 0.0 and cine_t < 9.2:
		await get_tree().process_frame
	await _shot("04_cine_end")
	_skip_cinematic()
	await _wait(1.0)
	await _shot("05_menu")
	_on_play()
	await _wait(1.0)
	await _shot("06_third")
	var p0: Vector3 = player.global_position
	touch.move_vec = Vector2(0, 1)
	await _wait(1.2)
	await _shot("07_walk")
	player.sprint = true
	await _wait(1.0)
	await _shot("08_run")
	player.sprint = false
	touch.move_vec = Vector2.ZERO
	print("AUTOTEST moved ", p0.distance_to(player.global_position), " m, on_floor=", player.is_on_floor())
	# камера у стены: развернуть камеру назад, проверить что внутри
	for a in 8:
		rig.look(PI / 4.0, 0.0)
		await _wait(0.25)
		print("AUTOTEST cam yaw ", rig.yaw, " inside=", rig.inside(rig.cam.global_position, 0.0), " len=", rig.cur_len)
	await _shot("09_cam_wall")
	player.try_jump()
	await _wait(1.1)
	await _shot("10_jump")
	await _wait(1.2)
	Settings.set_value("camera_mode", 2)
	await _wait(1.0)
	print("AUTOTEST top cam ", rig.cam.global_position, " inside=", rig.inside(rig.cam.global_position, 0.0))
	await _shot("11_top")
	Settings.set_value("camera_mode", 1)
	await _wait(0.8)
	await _shot("12_first")
	Settings.set_value("camera_mode", 0)
	Settings.set_value("lights_on", false)
	await _wait(0.8)
	await _shot("13_night")
	Settings.set_value("lights_on", true)
	_pause()
	ui.open_settings()
	await _wait(0.6)
	await _shot("14_settings_gfx")
	ui._show_tab(1)
	await _wait(0.3)
	await _shot("15_settings_cam")
	ui._show_tab(3)
	await _wait(0.3)
	await _shot("16_settings_sound")
	print("AUTOTEST done")
	get_tree().quit()
