extends Node
## Глобальные настройки игры (сохраняются в user://settings.cfg)

signal changed

const PATH := "user://settings.cfg"
const KEYS := ["quality", "world_scale", "camera_mode", "sensitivity", "invert_y", "fov",
	"show_fps", "vibration", "volume", "lights_on", "head_bob"]

## 0 — низкое, 1 — среднее, 2 — высокое, 3 — ультра
var quality := 2
var world_scale := 1.6
## 0 — от третьего лица, 1 — от первого лица, 2 — вид сверху
var camera_mode := 0
var sensitivity := 1.0
var invert_y := false
var fov := 70.0
var show_fps := false
var vibration := true
var volume := 0.8
var lights_on := true
var head_bob := true

const QUALITY_NAMES := ["Низкое", "Среднее", "Высокое", "Ультра"]
const SCALES := [1.0, 1.6, 2.2]


func _ready() -> void:
	load_cfg()


func load_cfg() -> void:
	var c := ConfigFile.new()
	if c.load(PATH) != OK:
		# первый запуск: подобрать качество под устройство
		var cores := OS.get_processor_count()
		quality = 1 if cores <= 4 else 2
		return
	for k in KEYS:
		set(k, c.get_value("settings", k, get(k)))
	if not SCALES.has(world_scale):
		world_scale = 1.6


func save_cfg() -> void:
	var c := ConfigFile.new()
	for k in KEYS:
		c.set_value("settings", k, get(k))
	c.save(PATH)


func set_value(key: String, value) -> void:
	if get(key) == value:
		return
	set(key, value)
	save_cfg()
	changed.emit()


func vibrate(ms: int) -> void:
	if vibration and OS.has_feature("mobile"):
		Input.vibrate_handheld(ms)
