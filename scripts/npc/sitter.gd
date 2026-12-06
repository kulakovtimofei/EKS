class_name Sitter
extends Node3D
## Человек, который никуда не идёт: сидит на лавке или за столиком кафе,
## стоит и слушает музыканта. Занятие задаёт позу и мелкую анимацию:
##   eat    — ест (рука ходит ко рту)
##   photo  — снимает еду на телефон, иногда вспышка
##   talk   — болтает, жестикулирует
##   phone  — уткнулся в телефон
##   rest   — просто сидит, глазеет по сторонам
##   listen — стоит, покачивается в такт, иногда хлопает
##   film   — стоит и снимает на телефон
## Если рядом пролетает самокат или разнесли его обед — вскакивает и машет руками.

const SIT := ["eat", "photo", "talk", "phone", "rest"]
const FAR_VIEW := 18.0

var seated := true
var activity := "rest"
var seat_height := 0.45
var seed_value := 0
var variant := ""                # "" — случайно, "tourist" — турист, "local" — местный, "vendor" — торговец

var _rng := RandomNumberGenerator.new()
var _parts := {}
var _t := 0.0
var _scared := 0.0
var _scare_cool := 0.0
var _base_yaw := 0.0
var _flash: MeshInstance3D
var _sit_y := 0.0
var _player: Scooter
var _tick := 0


static func create(pos: Vector3, facing: Vector3, activity_name: String, seed_num: int, is_seated := true, seat_h := 0.45) -> Sitter:
	var s := Sitter.new()
	s.position = pos
	s.rotation.y = atan2(-facing.x, -facing.z)
	s.activity = activity_name
	s.seed_value = seed_num
	s.seated = is_seated
	s.seat_height = seat_h
	return s


func _ready() -> void:
	add_to_group("sitter")
	_rng.seed = seed_value
	_t = _rng.randf() * 10.0
	_base_yaw = rotation.y
	if variant == "":
		variant = "tourist" if _rng.randf() < 0.6 else ""
	if variant == "vendor":
		# Торговец: белый халат, тёмные брюки, фартук
		_parts = NpcModels.human(self, _rng, Color("e8e8f0"), Color("27305a"))
		NpcModels._box(_parts.body, Vector3(0.44, 0.7, 0.05), Vector3(0, 1.0, -0.14), Color("f4f4f4"))
	elif variant == "tourist":
		_parts = NpcModels.tourist(self, _rng)
	else:
		_parts = NpcModels.human(self, _rng)
	if activity == "photo" or activity == "film":
		# Вспышка телефона — маленький яркий квадратик у руки
		_flash = MeshInstance3D.new()
		var q := BoxMesh.new()
		q.size = Vector3(0.09, 0.09, 0.02)
		_flash.mesh = q
		_flash.material_override = Build.unshaded(Color.WHITE)
		_flash.position = Vector3(0, -0.72, -0.06)
		_flash.visible = false
		(_parts.arms[1] as Node3D).add_child(_flash)
	NpcBake.flatten(self)
	var body: Node3D = _parts.body
	# Сидя: бёдра на высоте сиденья, ноги вперёд
	_sit_y = seat_height - 0.85 * body.scale.y + 0.09
	if seated:
		body.position.y = _sit_y
		for l in _parts.legs:
			(l as Node3D).rotation.x = 1.5
	for a in _parts.arms:
		(a as Node3D).rotation.x = 0.3 if seated else 0.0
	NpcBake.collapse(self, true, FAR_VIEW)      # дальше FAR_VIEW — один неподвижный меш


## Пришёл / ушёл (днём людей меньше, ночью больше)
func set_active(on: bool) -> void:
	visible = on
	set_process(on)


## Вскочить и возмущаться (сек)
func scare(time := 3.0) -> void:
	if _scare_cool > 0.0:
		return
	_scared = time
	_scare_cool = time + 4.0


func _process(delta: float) -> void:
	_scare_cool = maxf(0.0, _scare_cool - delta)
	if not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group("player") as Scooter
		if _player == null:
			return
	var to := _player.global_position - global_position
	var pd := Vector2(to.x, to.z).length()
	if pd > FAR_VIEW and _scared <= 0.0:
		return                         # издалека виден неподвижный меш — двигаться незачем
	if pd > 9.0:
		# Подальше — двигаемся через кадр
		_tick += 1
		if _tick % 2 != 0:
			return
		delta *= 2.0
	_t += delta
	var body: Node3D = _parts.body
	var legs: Array = _parts.legs
	var arms: Array = _parts.arms
	var k := clampf(10.0 * delta, 0.0, 1.0)

	# Самокат пронёсся вплотную — пугаемся; сидящих на лавке это ещё и сгоняет
	if _scared <= 0.0 and _scare_cool <= 0.0 and pd < 1.3 and absf(to.y) < 1.6 and (absf(_player.speed) > 3.0 or _player.airborne or _player.grinding):
		scare(2.5)
		if seated:
			Game.combo_add("Согнал с места", 80)

	if _scared > 0.0:
		_scared -= delta
		body.position.y = lerpf(body.position.y, 0.0, k)
		legs[0].rotation.x = lerpf(legs[0].rotation.x, 0.0, k)
		legs[1].rotation.x = lerpf(legs[1].rotation.x, 0.0, k)
		var up := 2.7 + sin(_t * 14.0) * 0.3
		arms[0].rotation.x = lerpf(arms[0].rotation.x, up, k)
		arms[1].rotation.x = lerpf(arms[1].rotation.x, up, k)
		rotation.y = lerp_angle(rotation.y, atan2(-to.x, -to.z), clampf(6.0 * delta, 0.0, 1.0))
		if _flash:
			_flash.visible = false
		return

	rotation.y = lerp_angle(rotation.y, _base_yaw, clampf(3.0 * delta, 0.0, 1.0))
	if seated:
		body.position.y = lerpf(body.position.y, _sit_y, k)
		legs[0].rotation.x = lerpf(legs[0].rotation.x, 1.5, k)
		legs[1].rotation.x = lerpf(legs[1].rotation.x, 1.5, k)
	var a0 := 0.3 if seated else 0.0
	var a1 := 0.3 if seated else 0.0
	match activity:
		"eat":
			a1 = 0.9 + maxf(0.0, sin(_t * 2.2)) * 1.3            # вилка ко рту
			a0 = 0.8
		"photo":
			a0 = 1.2
			a1 = 1.25 + sin(_t * 0.9) * 0.08                     # целится в тарелку
			_flash.visible = fmod(_t, 3.4) < 0.09
		"talk":
			a0 = 0.7 + sin(_t * 4.3) * 0.5
			a1 = 0.6 + sin(_t * 3.1 + 1.0) * 0.4
			rotation.y = _base_yaw + sin(_t * 0.7) * 0.25
		"phone":
			a1 = 1.2
		"rest":
			rotation.y = _base_yaw + sin(_t * 0.4) * 0.5
		"listen":
			body.position.y = absf(sin(_t * 3.6)) * 0.03          # качается в такт
			if fmod(_t, 9.0) < 2.0:                                # хлопает
				a0 = 1.3 + sin(_t * 20.0) * 0.2
				a1 = 1.3 - sin(_t * 20.0) * 0.2
		"film":
			a1 = 1.5
			a0 = 0.2
			_flash.visible = fmod(_t, 5.0) < 0.08
	arms[0].rotation.x = lerpf(arms[0].rotation.x, a0, k)
	arms[1].rotation.x = lerpf(arms[1].rotation.x, a1, k)
