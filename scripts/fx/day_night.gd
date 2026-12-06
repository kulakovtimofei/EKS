class_name DayNight
extends Node
## Смена дня и ночи: каждые пять минут. День (последние 25 с — закат), потом ночь
## (последние 25 с — рассвет). Заезд начинается случайно днём или ночью.
## Ночью: тёмно-синее небо, лунный свет вместо солнца, горят фонари и окна домов,
## у самоката включается фара, свечение ярче. Очки за комбо ночью ×1.5.
## Уровень отдаёт сюда своё небо, окружение и солнце; дневные значения
## запоминаются при старте, ночные заданы здесь.

const PHASE := 300.0                    # смена каждые пять минут
const DUSK := 25.0
const DAWN := 25.0
const DAY := PHASE - DUSK
const NIGHT := PHASE - DAWN
const CYCLE := DAY + DUSK + NIGHT + DAWN
const NIGHT_BONUS := 1.5

const N_SKY_TOP := Color("060a1e")
const N_SKY_HORIZON := Color("1a2348")
const N_GROUND := Color("0c1024")
const N_AMBIENT := Color("5466a0")
const N_SUN := Color("9db2ff")          # луна
const N_FOG := Color("121834")
const SUNSET := Color("ff7a3a")

var env: Environment
var sky: ProceduralSkyMaterial
var sun: DirectionalLight3D
var dim_materials: Array = []           # неосвещаемые дальние объекты (гора, море): ночью темнеют

## С чего начинать: "" — случайно день или ночь, "day" / "night" — для тестов и снимков
static var start_mode := ""

var time := 0.0                         # секунд от начала дня
var night := 0.0                        # 0 — день, 1 — ночь

var _d := {}                            # дневные значения
var _dim_colors: Array[Color] = []
var _lamps: Array[OmniLight3D] = []
var _lamps_found := false
var _head: SpotLight3D
var _applied := -1.0
var _was_night := false


func _ready() -> void:
	var night_start := start_mode == "night"
	if start_mode == "":
		var rng := RandomNumberGenerator.new()
		rng.randomize()                  # свой генератор: уровень может зафиксировать общий seed
		night_start = rng.randf() < 0.5
	time = PHASE if night_start else 0.0
	_was_night = night_start
	_d = {
		"top": sky.sky_top_color, "horizon": sky.sky_horizon_color,
		"g_horizon": sky.ground_horizon_color, "g_bottom": sky.ground_bottom_color,
		"ambient": env.ambient_light_color, "ambient_e": env.ambient_light_energy,
		"sun": sun.light_color, "sun_e": sun.light_energy,
		"fog": env.fog_light_color, "exposure": env.tonemap_exposure,
		"glow": env.glow_intensity, "bloom": env.glow_bloom,
	}
	for m in dim_materials:
		_dim_colors.append((m as BaseMaterial3D).albedo_color)
	_apply(_factor(time))


## Перевести часы (сек от начала дня) — для тестов и снимков
func set_time(t: float) -> void:
	time = fposmod(t, CYCLE)
	_apply(_factor(time))


func is_night() -> bool:
	return night > 0.5


static func _factor(t: float) -> float:
	if t < DAY:
		return 0.0
	if t < DAY + DUSK:
		return smoothstep(0.0, 1.0, (t - DAY) / DUSK)
	if t < DAY + DUSK + NIGHT:
		return 1.0
	return 1.0 - smoothstep(0.0, 1.0, (t - DAY - DUSK - NIGHT) / DAWN)


func _process(delta: float) -> void:
	time = fposmod(time + delta / maxf(Engine.time_scale, 0.001), CYCLE)
	var n := _factor(time)
	if not _lamps_found or absf(n - _applied) > 0.002:
		_apply(n)
	if is_night() != _was_night:
		_was_night = is_night()
		Game.trick_popup.emit("НОЧЬ В КАТАНИИ · очки ×1.5" if _was_night else "УТРО")


func _apply(n: float) -> void:
	_applied = n
	night = n
	# Закат: на середине перехода горизонт рыжеет
	var glow_k := 4.0 * n * (1.0 - n)
	sky.sky_top_color = (_d.top as Color).lerp(N_SKY_TOP, n)
	sky.sky_horizon_color = (_d.horizon as Color).lerp(N_SKY_HORIZON, n).lerp(SUNSET, glow_k * 0.55)
	sky.ground_horizon_color = (_d.g_horizon as Color).lerp(N_SKY_HORIZON, n).lerp(SUNSET, glow_k * 0.4)
	sky.ground_bottom_color = (_d.g_bottom as Color).lerp(N_GROUND, n)
	env.ambient_light_color = (_d.ambient as Color).lerp(N_AMBIENT, n)
	env.ambient_light_energy = lerpf(_d.ambient_e, 0.62 if OS.has_feature("web") else 0.5, n)
	env.fog_light_color = (_d.fog as Color).lerp(N_FOG, n).lerp(SUNSET, glow_k * 0.25)
	env.tonemap_exposure = lerpf(_d.exposure, 1.0, n)
	env.glow_intensity = lerpf(_d.glow, 1.5, n)
	env.glow_bloom = lerpf(_d.bloom, 0.22, n)
	sun.light_color = (_d.sun as Color).lerp(SUNSET, glow_k * 0.6).lerp(N_SUN, n)
	sun.light_energy = lerpf(_d.sun_e, 0.32, n)
	for i in dim_materials.size():
		var c := _dim_colors[i]
		var dark := Color(c.r * 0.12, c.g * 0.14, c.b * 0.24, c.a)
		(dim_materials[i] as BaseMaterial3D).albedo_color = c.lerp(dark, n)
	# Окна домов
	for m in Psx.night_walls:
		# Днём свечение выключено целиком, чтобы фасады не платили за него
		(m as StandardMaterial3D).emission_enabled = n > 0.01
		(m as StandardMaterial3D).emission_energy_multiplier = n * 1.7
	# Гирлянды и свечи
	for m in Psx.night_glow:
		(m as ShaderMaterial).set_shader_parameter("glow", lerpf(m.get_meta("day"), m.get_meta("night"), n))
	# Фонари: днём выключены совсем (и ничего не стоят), ночью светят
	if not _lamps_found and is_inside_tree():
		for c in get_parent().get_children():
			if c is OmniLight3D:
				_lamps.append(c)
		_lamps_found = not _lamps.is_empty() or Engine.get_process_frames() > 5
	for l in _lamps:
		l.visible = n > 0.02
		l.light_energy = 2.6 * n
		l.omni_range = 13.0
		l.distance_fade_enabled = true       # дальние фонари не считаются
		l.distance_fade_begin = 45.0
		l.distance_fade_length = 12.0
	# Фара самоката
	if _head == null and is_inside_tree():
		var pl := get_tree().get_first_node_in_group("player") as Node3D
		if pl:
			_head = SpotLight3D.new()
			_head.position = Vector3(0, 1.0, -0.45)
			_head.rotation.x = -0.22
			_head.spot_range = 16.0
			_head.spot_angle = 36.0
			_head.light_color = Color("fff2d0")
			pl.add_child(_head)
	if _head:
		_head.visible = n > 0.02
		_head.light_energy = 4.0 * n
	Game.night_bonus = NIGHT_BONUS if n > 0.5 else 1.0
