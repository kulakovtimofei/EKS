class_name Scooter
extends CharacterBody3D
## Самокат и райдер.
## Физика: тело — шар, который катится по любой поверхности. На земле
## up_direction следует за нормалью, поэтому можно заезжать на квотеры
## и вёрт. Скорость — скаляр вдоль поверхности, гравитация тянет вниз по
## склону. На вылете с вёрта горизонтальный снос гасится, чтобы райдер
## вернулся на тот же склон. При приземлении курс берётся из вектора
## скорости, а разворот тела сверяется с ним: вперёд или задом (фейки)
## чисто, боком — падение.
##
## Трюки в воздухе (держи кнопку — крутится дальше, каждый оборот в комбо):
##   J — хвостовой вихрь (дека), W+J / S+J — сальто вперёд / назад;
##   K — пропеллер руля, W+K / S+K — грэбы (поза, очки капают, пока держишь).
## Приземлиться посреди оборота или не отпустив грэб — падение.
## Падение — настоящее: райдер слетает с самоката физическим телом, кувыркается
## и машет руками-ногами, потом поднимает самокат там, где упал.
## Люди при столкновении падают сами, райдер только теряет скорость; сбивает машина.
## Полиция при касании «арестовывает»: райдер слезает и стоит, пока выписывают штраф.
## Грайнд: в полёте вдоль грани (бордюр, плита, перила, обод фонтана)
## самокат сам цепляется за неё и скользит; прыжок — соскок.

@export var max_speed := 17.0
@export var push_accel := 9.0
@export var brake_force := 16.0
@export var rolling_friction := 0.5
@export var turn_speed := 2.7
@export var jump_velocity := 8.0
@export var gravity := 22.0
@export var air_spin_speed := 7.5
@export var land_grace := 0.6

@export_group("Электромотор")
@export var battery_drain := 1.0 / 75.0   # доля заряда в секунду на полном газу
@export var idle_drain := 1.0 / 900.0     # фоновая (фара, контроллер)
@export var kick_accel := 2.5             # толкаемся ногой, когда сел аккумулятор
@export var kick_max_speed := 3.5         # с пустой батареей быстрее не разогнаться
@export var dead_drag := 6.0              # м/с²: мёртвый мотор тормозит накат до скорости толчка

@export_group("Грайнд")
@export var grind_friction := 1.0         # м/с²: скольжение понемногу гаснет
@export var grind_brake := 7.0            # м/с²: тормоз ногой на грани
@export var grind_points := 140.0         # очков в секунду на хорошей скорости

const RADIUS := 0.4
const GROUND_MAX := 0.87      # ~50°: перегиб между соседними гранями, при котором ещё «едем»
const LAND_MAX := 1.52        # ~87°: на что можно приземлиться из воздуха
const LAND_TOLERANCE := 1.2   # рад (~70°): боком — только почти ровно поперёк
const TRICK_DONE := 0.65      # трюк засчитан и докручивается сам, если выполнен на 65%
const AUTO_ALIGN := 5.0       # рад/с: без нажатий в воздухе доворачиваемся к ровной посадке
const MAX_CHARGE := 0.35      # с: удерживай прыжок — олли выше

const GRIND_SNAP := 0.6       # м по горизонтали: ближе — цепляемся за грань
const GRIND_MIN_SPEED := 3.0  # медленнее не цепляемся
const GRIND_END_SPEED := 1.5  # медленнее — сваливаемся с грани
const GRAB_MIN := 0.2         # с: грэб засчитан, если продержал столько
const GRAB_PIVOT := Vector3(0.0, 1.05, -0.3)   # вокруг рук на руле поворачивается тело в грэбе

## Вращения: slot — что крутится (дека, руль, всё тело); в одном слоте один трюк,
## разные слоты можно крутить одновременно.
const SPINS := {
	"whip":  {"slot": "deck", "name": "Хвостовой вихрь", "points": 300, "dur": 0.38},
	"bars":  {"slot": "bars", "name": "Пропеллер руля",  "points": 250, "dur": 0.32},
	"front": {"slot": "body", "name": "Комета вперёд",   "points": 400, "dur": 0.5},
	"back":  {"slot": "body", "name": "Обратная петля",  "points": 450, "dur": 0.55},
}
## Грэбы: поза, пока держишь кнопку. lean — наклон тела вокруг рук, legs — мах ногами.
const GRABS := {
	"superman": {"name": "Супермен",  "points": 200, "rate": 300.0, "lean": -1.15, "legs": -0.35},
	"nofoot":   {"name": "Ноу-футер", "points": 150, "rate": 220.0, "lean": 0.12,  "legs": 1.1},
}

signal battery_empty

var speed := 0.0               # >0 вперёд, <0 задом (фейки)
var battery := 1.0             # 0..1
var _low_warned := false
var airborne := false
var bailed := false
var grinding := false
var arrested := false          # стоим рядом с самокатом, полицейский выписывает штраф

var _align: Node3D             # наклон по нормали земли
var _pose: Node3D              # вращения трюков
var _deck: Node3D
var _bars: Node3D
var _rider: Node3D
var _legs: Array[Node3D] = []
var _arms: Array[Node3D] = []

var _ground_n := Vector3.UP
var _was_on_floor := true
var _air_yaw := 0.0
var _heading_yaw := 0.0
var _spins := {}               # слот -> {kind, p (доля текущего оборота), n (оборотов), action}
var _grab := ""                # активный грэб
var _grab_pose := ""           # чью позу показываем (остаётся, пока поза не разошлась)
var _grab_time := 0.0
var _grab_blend := 0.0
var _crouch := 0.0
var _grace := 0.0
var _edges: Array = []         # грани для грайнда: [[a, b], ...]
var _edges_wait := 3           # физике нужно пару кадров, чтобы зарегистрировать уровень
var _edge := -1
var _grind_pos := 0.0          # метров от начала грани
var _grind_sign := 1.0         # едем от a к b или обратно
var _grind_speed := 0.0
var _grind_stance := 0.0       # разворот тела на грани: 0 — вдоль, ±90° — боком
var _grind_cool := 0.0
var _sparks: CPUParticles3D
var _skin: RiderSkin
var _rag: RigidBody3D          # тело райдера во время падения
var _rag_shape: CollisionShape3D
var _rag_on := false
var _rag_t := 0.0
var _arrest_t := 0.0
var _arrest_dur := 0.0
var _arrest_cop: Node3D
var _arrest_yaw := 0.0
var _bail_timer := 0.0
var _push_anim := 0.0
var _spawn: Transform3D
var _charging := false
var _jump_down := false
var _jump_edge := false     # своё определение нажатия — надёжнее just_pressed в физике
var _charge := 0.0
var _spin_input := false


func _ready() -> void:
	add_to_group("player")
	_spawn = global_transform
	_heading_yaw = global_rotation.y
	floor_snap_length = 0.5
	floor_max_angle = LAND_MAX
	floor_stop_on_slope = false
	floor_block_on_wall = false
	floor_constant_speed = false
	safe_margin = 0.02
	_build_body()


# ---------- Публичное ----------

func is_doing_trick() -> bool:
	return grinding or not _spins.is_empty() or _grab != "" or (airborne and absf(_air_yaw) > 1.0)


func is_grabbing() -> bool:
	return _grab != "" or _grab_blend >= 0.5


func heading_yaw() -> float:
	## Куда реально едем — для камеры
	return _heading_yaw


func camera_target() -> Vector3:
	## За чем следить камере: при падении — за улетевшим райдером
	return _rag.global_position - Vector3.UP * 0.6 if _rag_on else global_position


func landing_ok() -> bool:
	## Для подсказки в HUD: приземлимся ли чисто, если коснёмся земли сейчас
	if not airborne or bailed:
		return true
	if not _tricks_ok():
		return false
	var off := absf(wrapf(_air_yaw, -PI * 0.5, PI * 0.5))
	return off < LAND_TOLERANCE - 0.3 or off > PI - LAND_TOLERANCE


func charge_ratio() -> float:
	return _charge / MAX_CHARGE if _charging else 0.0


func set_battery(value: float) -> void:
	battery = clampf(value, 0.0, 1.0)
	_low_warned = battery < 0.15


func on_npc_hit(kind: String, strength: float) -> void:
	## Столкновение. Люди (пешеход, курьер) падают сами — мы только теряем скорость.
	## Машина сбивает нас. strength — насколько больно.
	if bailed or arrested:
		return
	if kind == "pedestrian" or kind == "courier":
		if absf(speed) > 3.5 or airborne:
			Game.npc_hit.emit(kind)          # тряска камеры; полиция это видит
		speed *= 0.75
		velocity.x *= 0.75
		velocity.z *= 0.75
		return
	if absf(speed) > 3.5 or strength > 1.5 or airborne:
		speed *= 0.2
		velocity *= 0.2
		_bail()
		Game.npc_hit.emit(kind)
	else:
		speed *= 0.3


## Отскок вверх от того, на что упали (прохожий): остаёмся в воздухе, комбо продолжается
func bounce_off(power := 9.5) -> void:
	velocity.y = power
	floor_snap_length = 0.0
	_grind_cool = 0.15


## Полицейский снял с самоката: стоим рядом time секунд, управление отключено.
func arrest(cop: Node3D, time: float) -> bool:
	if arrested:
		return false
	if bailed:
		_end_bail()
	arrested = true
	_arrest_t = time
	_arrest_dur = time
	_arrest_cop = cop
	_arrest_yaw = _heading_yaw
	grinding = false
	airborne = false
	_charging = false
	speed = 0.0
	velocity = Vector3(0.0, minf(velocity.y, 0.0), 0.0)
	Game.set_slowmo(false)
	Game.combo_drop()
	_reset_pose()
	if _skin:
		_skin.set_standing(true)
	return true


func _arrest_step(delta: float) -> void:
	# Стоим на месте; если поймали в воздухе — сначала опускаемся на землю, сцена ждёт
	velocity.x = 0.0
	velocity.z = 0.0
	velocity.y = 0.0 if is_on_floor() else velocity.y - gravity * delta
	up_direction = Vector3.UP
	floor_snap_length = 0.5
	move_and_slide()
	if not is_on_floor():
		return
	_arrest_t -= delta
	var t := _arrest_dur - _arrest_t
	var k := smoothstep(0.0, 0.3, t) * smoothstep(0.0, 0.3, _arrest_t)     # сошёл … вернулся
	# Райдер делает шаг в сторону от самоката — на землю, а не на высоту деки —
	# и поворачивается к полицейскому
	_rider.position = Vector3(0.8 * k, -0.185 * k, 0.15 * k)
	if is_instance_valid(_arrest_cop):
		var to := global_basis.inverse() * (_arrest_cop.global_position - global_position)
		_rider.rotation.y = lerp_angle(_rider.rotation.y, atan2(-to.x, -to.z) * k, clampf(8.0 * delta, 0.0, 1.0))
	# Разводит руками и чешет затылок
	var shrug := maxf(0.0, sin(t * 1.9)) * k
	_arms[0].rotation.x = lerpf(_arms[0].rotation.x, 0.5 * shrug, clampf(8.0 * delta, 0.0, 1.0))
	_arms[1].rotation.x = lerpf(_arms[1].rotation.x, (2.4 if fmod(t, 4.0) > 3.1 else 0.5 * shrug) * k, clampf(8.0 * delta, 0.0, 1.0))
	_legs[0].rotation.x = 0.0
	_legs[1].rotation.x = 0.0
	# Камера заходит сбоку, чтобы было видно обоих
	_heading_yaw = _arrest_yaw + 0.9 * k
	if _arrest_t <= 0.0:
		arrested = false
		_arrest_cop = null
		_heading_yaw = _arrest_yaw
		_rider.position = Vector3.ZERO
		_rider.rotation = Vector3.ZERO
		_arms[0].rotation.x = 0.0
		_arms[1].rotation.x = 0.0
		if _skin:
			_skin.set_standing(false)
		_was_on_floor = true


func _drain(amount: float) -> void:
	var was := battery
	battery = maxf(0.0, battery - amount)
	if battery < 0.15 and not _low_warned:
		_low_warned = true
		Game.trick_popup.emit("Батарея садится!")
	if was > 0.0 and battery <= 0.0:
		Game.trick_popup.emit("Батарея на нуле")
		battery_empty.emit()


func respawn() -> void:
	global_transform = _spawn
	velocity = Vector3.ZERO
	speed = 0.0
	if _rag_on:
		_stop_ragdoll()
	if arrested:
		arrested = false
		_rider.position = Vector3.ZERO
		_rider.rotation = Vector3.ZERO
		if _skin:
			_skin.set_standing(false)
	bailed = false
	grinding = false
	airborne = false
	_was_on_floor = true
	up_direction = Vector3.UP
	_ground_n = Vector3.UP
	_heading_yaw = global_rotation.y
	_reset_pose()
	Game.set_slowmo(false)
	Game.combo_drop()


# ---------- Цикл ----------

func _physics_process(delta: float) -> void:
	if Input.is_action_just_pressed("restart") or global_position.y < -30.0:
		respawn()

	if arrested:
		_arrest_step(delta)
		return

	var steer := Input.get_axis("turn_right", "turn_left")
	var throttle := Input.get_axis("brake", "push")

	if bailed:
		_bail_timer -= delta
		_rag_t += delta
		steer = 0.0
		throttle = -1.0
		if _bail_timer <= 0.0:
			_end_bail()

	var jd := Input.is_action_pressed("jump")
	_jump_edge = jd and not _jump_down
	_jump_down = jd

	_grind_cool = maxf(0.0, _grind_cool - delta)
	if _edges_wait > 0:
		_edges_wait -= 1
		if _edges_wait == 0:
			_edges = GrindEdges.collect(get_parent(), get_world_3d().direct_space_state, [get_rid()])

	if grinding:
		_grind(delta, steer, throttle)
		_update_heading()
		_animate(delta)
		return

	var on_floor := is_on_floor()
	if on_floor:
		_ground_n = get_floor_normal()
		if not _was_on_floor:
			_on_land()
		airborne = false
		_ground(delta, steer, throttle)
	else:
		if _was_on_floor:
			_on_takeoff()
		airborne = true
		_air(delta, steer)

	move_and_slide()
	if airborne and _try_grind():
		on_floor = false

	# Влетели в препятствие — скорость гаснет
	if is_on_floor() and is_on_wall():
		var real := get_real_velocity().length()
		if real + 1.5 < absf(speed):
			speed = signf(speed) * real

	_update_heading()
	_was_on_floor = on_floor
	_animate(delta)


func _ground(delta: float, steer: float, throttle: float) -> void:
	# Касание ребра коробки даёт кривую нормаль — тогда «верх» не трогаем
	up_direction = _ground_n if _ground_n.y > 0.6 else Vector3.UP
	floor_max_angle = GROUND_MAX

	# Комбо копится, пока не истечёт пауза после приземления: успел
	# прыгнуть снова или зацепить грань — цепочка продолжается.
	if _grace > 0.0 and not bailed:
		_grace -= delta
		if _grace <= 0.0:
			Game.combo_bank()
	elif Game.has_combo() and not _charging and not bailed:
		_grace = land_grace            # комбо началось прямо на земле (птицы, столик) — тоже закроется

	var fwd := _plane_forward(_ground_n)
	# Гравитация вдоль склона — разгоняет вниз, тормозит вверх
	var g_t := (Vector3.DOWN * gravity).slide(_ground_n)
	speed += g_t.dot(fwd) * delta

	var flatness := clampf(_ground_n.y, 0.0, 1.0)
	battery = maxf(0.0, battery - idle_drain * delta)
	if throttle > 0.0 and not bailed:
		if battery > 0.0:
			# Мотор: плавная тяга, слабеет к максималке и на разряженной батарее
			var power := clampf(0.35 + battery * 1.3, 0.0, 1.0)
			var top := max_speed * power
			if speed < top:
				speed = minf(top, speed + push_accel * throttle * flatness * (1.0 - speed / (top + 0.01) * 0.5) * delta)
			_drain(battery_drain * throttle * delta)
		else:
			# Батарея сдохла — толкаемся ногой
			if speed < kick_max_speed:
				speed = minf(kick_max_speed, speed + kick_accel * throttle * flatness * delta)
			_push_anim += delta * 7.0
	elif throttle < 0.0:
		speed = move_toward(speed, 0.0, brake_force * -throttle * delta)
	else:
		speed = move_toward(speed, 0.0, rolling_friction * delta)
	if battery <= 0.0 and absf(speed) > kick_max_speed:
		# Мёртвый мотор-колесо тормозит: накат быстро падает до скорости толчка
		speed = move_toward(speed, signf(speed) * kick_max_speed, dead_drag * delta)
	speed = clampf(speed, -max_speed * 1.5, max_speed * 1.5)

	var turn_factor := clampf(absf(speed) / 4.0, 0.3, 1.0)
	rotate_y(steer * turn_speed * turn_factor * delta)
	fwd = _plane_forward(_ground_n)
	velocity = fwd * speed

	# Олли: нажал — приседаешь (до MAX_CHARGE), отпустил — прыжок.
	# Короткое нажатие = обычный прыжок, удержание = выше.
	var k := _ollie_input(delta)
	if k > 0.0:
		# На склоне прыгаем от поверхности, у края бордюра — строго вверх
		if _ground_n.y > 0.75:
			velocity += _ground_n * jump_velocity * k
		else:
			velocity.y = maxf(velocity.y, 0.0) + jump_velocity * k
		_grace = 0.0               # прыгнул до истечения паузы — комбо продолжается
		floor_snap_length = 0.0


## Олли: нажал — приседаешь (до MAX_CHARGE), отпустил — прыжок.
## Возвращает множитель прыжка в кадр отрыва, иначе 0.
func _ollie_input(delta: float) -> float:
	if _jump_edge and not bailed:
		_charging = true
		_charge = 0.0
	if _charging:
		_charge = minf(MAX_CHARGE, _charge + delta)
		if not Input.is_action_pressed("jump") or _charge >= MAX_CHARGE:
			_charging = false
			return 1.0 + 0.4 * (_charge / MAX_CHARGE)
	return 0.0


func _air(delta: float, steer: float) -> void:
	up_direction = Vector3.UP
	floor_max_angle = LAND_MAX
	velocity.y -= gravity * delta
	if not bailed:
		# Крутимся, только если руль нажат уже в воздухе — удержание A/D
		# с земли не закручивает случайно.
		if absf(steer) < 0.1:
			_spin_input = true
		if _spin_input and absf(steer) > 0.1:
			_air_yaw += steer * air_spin_speed * delta
		else:
			var target := roundf(_air_yaw / PI) * PI
			_air_yaw = move_toward(_air_yaw, target, AUTO_ALIGN * delta)

	if not bailed:
		var fwd_held := Input.is_action_pressed("push")
		var back_held := Input.is_action_pressed("brake")
		if Input.is_action_just_pressed("trick"):
			_start_spin("front" if fwd_held else ("back" if back_held else "whip"), "trick")
		if Input.is_action_just_pressed("bars"):
			if fwd_held:
				_start_grab("superman")
			elif back_held:
				_start_grab("nofoot")
			else:
				_start_spin("bars", "bars")
	_update_tricks(delta)

	Game.set_slowmo(Input.is_action_pressed("slowmo") and not bailed)


# ---------- Трюки ----------

func _start_spin(kind: String, action: String) -> void:
	var t: Dictionary = SPINS[kind]
	if _spins.has(t.slot) or (t.slot == "body" and _grab != ""):
		return
	_spins[t.slot] = {"kind": kind, "p": 0.0, "n": 1, "action": action}
	Game.combo_add(t.name, t.points)


func _start_grab(kind: String) -> void:
	if _grab != "" or _spins.has("body"):
		return
	_grab = kind
	_grab_pose = kind
	_grab_time = 0.0


func _update_tricks(delta: float) -> void:
	for slot in _spins.keys():
		var sp: Dictionary = _spins[slot]
		var t: Dictionary = SPINS[sp.kind]
		sp.p += delta / t.dur
		if sp.p >= 1.0:
			if Input.is_action_pressed(sp.action) and not bailed:
				# Кнопка всё ещё зажата — идём на следующий оборот
				sp.p -= 1.0
				sp.n += 1
				Game.combo_add("%s ×%d" % [t.name, sp.n], t.points * (0.5 + 0.5 * sp.n))
			else:
				_spins.erase(slot)
	if _grab != "":
		var g: Dictionary = GRABS[_grab]
		if Input.is_action_pressed("bars") and not bailed:
			var before := _grab_time
			_grab_time += delta
			if before < GRAB_MIN and _grab_time >= GRAB_MIN:
				Game.combo_add(g.name, g.points)
			elif _grab_time > GRAB_MIN:
				Game.combo_add_points(g.rate * delta)
		else:
			_grab = ""
	_grab_blend = move_toward(_grab_blend, 1.0 if _grab != "" else 0.0, delta * 7.0)


## Можно ли сейчас чисто встать на колёса (или на грань)
func _tricks_ok() -> bool:
	for sp in _spins.values():
		if sp.p < TRICK_DONE:
			return false
	return _grab == "" and _grab_blend < 0.5


func _finish_tricks() -> void:
	_spins.clear()
	_grab = ""


# ---------- Грайнд ----------

func _edge_dir(i: int) -> Vector3:
	return ((_edges[i][1] as Vector3) - (_edges[i][0] as Vector3)).normalized()


func _edge_len(i: int) -> float:
	return (_edges[i][0] as Vector3).distance_to(_edges[i][1])


## В полёте: если летим вдоль грани и почти касаемся её — цепляемся.
func _try_grind() -> bool:
	if _grind_cool > 0.0 or bailed or velocity.y > 1.5 or _edges.is_empty() or not _tricks_ok():
		return false
	var hv := Vector3(velocity.x, 0.0, velocity.z)
	var hs := hv.length()
	if hs < GRIND_MIN_SPEED:
		return false
	var p := global_position
	var best := -1
	var best_d := GRIND_SNAP
	var best_t := 0.0
	for i in _edges.size():
		var a: Vector3 = _edges[i][0]
		var ab: Vector3 = (_edges[i][1] as Vector3) - a
		var l2 := ab.length_squared()
		var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
		var c := a + ab * t
		var dv := p.y - c.y
		if dv < -0.4 or dv > 0.5:
			continue
		var dh := Vector2(p.x - c.x, p.z - c.z).length()
		if dh >= best_d:
			continue
		if absf(hv.dot(ab)) / (hs * sqrt(l2)) < 0.3:
			continue                      # поперёк грани — просто перелетаем
		best = i
		best_d = dh
		best_t = t
	if best < 0:
		return false

	_finish_tricks()
	var dir := _edge_dir(best)
	_edge = best
	_grind_sign = 1.0 if hv.dot(dir) >= 0.0 else -1.0
	_grind_pos = best_t * _edge_len(best)
	_grind_speed = maxf(hs, 4.0)
	var travel := dir * _grind_sign
	var travel_yaw := atan2(-travel.x, -travel.z)
	var body_yaw := global_rotation.y + _air_yaw
	var half_turns := roundi(_air_yaw / PI)
	var diff := wrapf(body_yaw - travel_yaw, -PI, PI)
	var sideways := absf(diff) > PI * 0.25 and absf(diff) < PI * 0.75
	_grind_stance = signf(diff) * PI * 0.5 if sideways else 0.0
	rotation.y = travel_yaw
	_air_yaw = 0.0
	grinding = true
	airborne = false
	_charging = false
	_grace = 0.0
	Game.set_slowmo(false)
	if half_turns != 0:
		Game.combo_add("Разворот %d" % (absi(half_turns) * 180), 120 * absi(half_turns))
	Game.combo_add("Слайд боком" if sideways else "Грайнд", 200 if sideways else 150)
	_place_on_edge()
	return true


func _place_on_edge() -> void:
	var travel := _edge_dir(_edge) * _grind_sign
	global_position = (_edges[_edge][0] as Vector3) + _edge_dir(_edge) * _grind_pos
	velocity = travel * _grind_speed
	speed = _grind_speed


func _grind(delta: float, steer: float, throttle: float) -> void:
	if bailed:
		_leave_grind(0.0, 0.0)
		return
	var travel := _edge_dir(_edge) * _grind_sign
	# Скольжение гаснет само, тормоз гасит быстрее, под уклон разгоняет
	_grind_speed -= gravity * travel.y * delta
	_grind_speed = move_toward(_grind_speed, 0.0, (grind_brake if throttle < 0.0 else grind_friction) * delta)
	battery = maxf(0.0, battery - idle_drain * delta)
	Game.combo_add_points(grind_points * clampf(_grind_speed / 8.0, 0.4, 1.6) * delta)

	# Упёрлись во что-то на грани — слетаем
	var hit := move_and_collide(travel * _grind_speed * delta, true)
	if hit and hit.get_normal().dot(travel) < -0.6:
		_grind_speed *= 0.3
		_leave_grind(0.0, 0.0)
		return

	_grind_pos += _grind_speed * _grind_sign * delta
	var length := _edge_len(_edge)
	if _grind_pos < 0.0 or _grind_pos > length:
		# Грань кончилась: если дальше почти по прямой идёт следующая — переходим на неё
		var end: Vector3 = _edges[_edge][1 if _grind_sign > 0.0 else 0]
		var over := _grind_pos - length if _grind_sign > 0.0 else -_grind_pos
		if not _chain_edge(end, travel, over):
			global_position = end + travel * over
			_leave_grind(0.0, 0.0)
			return
	_place_on_edge()

	if _grind_speed < GRIND_END_SPEED:
		_leave_grind(0.0, 0.0)
		return
	var k := _ollie_input(delta)
	if k > 0.0:
		_leave_grind(k, steer)


func _chain_edge(end: Vector3, travel: Vector3, over: float) -> bool:
	var best := -1
	var best_dot := 0.3
	var best_sign := 1.0
	for i in _edges.size():
		if i == _edge:
			continue
		var dir := _edge_dir(i)
		for sgn in [1.0, -1.0]:
			var start: Vector3 = _edges[i][0 if sgn > 0.0 else 1]
			if start.distance_squared_to(end) > 0.1:
				continue
			var d: float = (dir * sgn).dot(travel)
			if d > best_dot:
				best = i
				best_dot = d
				best_sign = sgn
	if best < 0:
		return false
	_edge = best
	_grind_sign = best_sign
	_grind_pos = over if best_sign > 0.0 else _edge_len(best) - over
	var t2 := _edge_dir(best) * best_sign
	rotation.y = atan2(-t2.x, -t2.z)
	return true


## Соскок: jump_k > 0 — прыжком (steer уводит в сторону), 0 — просто слетели.
func _leave_grind(jump_k: float, steer: float) -> void:
	var travel := _edge_dir(_edge) * _grind_sign
	grinding = false
	airborne = true
	_was_on_floor = false
	_grind_cool = 0.3
	_charging = false
	_air_yaw = _grind_stance * 0.9      # из слайда боком тело само доворачивается вперёд
	_grind_stance = 0.0
	_spin_input = absf(steer) < 0.1
	up_direction = Vector3.UP
	floor_snap_length = 0.0
	velocity = travel * _grind_speed
	if jump_k > 0.0:
		var side := travel.cross(Vector3.UP).normalized()
		velocity += Vector3.UP * jump_velocity * jump_k - side * steer * 2.5


# ---------- Взлёт / приземление ----------

func _on_takeoff() -> void:
	_air_yaw = 0.0
	_charging = false
	_spin_input = absf(Input.get_axis("turn_right", "turn_left")) < 0.1
	_grace = 0.0
	up_direction = Vector3.UP
	# Вылет с вёрта: убираем снос на площадку и чуть подталкиваем обратно,
	# чтобы райдер вернулся на склон.
	if _ground_n.y < 0.4:
		var nh := Vector3(_ground_n.x, 0.0, _ground_n.z).normalized()
		var into := velocity.dot(-nh)
		if into > 0.0:
			velocity += nh * into
		velocity += nh * 0.6


func _on_land() -> void:
	floor_snap_length = 0.5
	Game.set_slowmo(false)
	var n := _ground_n
	var v := velocity.slide(n)
	var spd := v.length()
	var body_yaw := global_rotation.y + _air_yaw
	var half_turns := roundi(_air_yaw / PI)
	# Почти законченный оборот докручиваем, а не роняем
	var clean := _tricks_ok() and not bailed
	_finish_tricks()

	var dir := Vector3.ZERO
	if spd > 0.6:
		dir = _heading_from_plane_dir(v / spd, n)
	elif n.y < 0.9:
		dir = Vector3(n.x, 0.0, n.z).normalized()   # почти стоим — лицом вниз по склону

	if dir != Vector3.ZERO:
		var vel_yaw := atan2(-dir.x, -dir.z)
		var diff := wrapf(body_yaw - vel_yaw, -PI, PI)
		if absf(diff) < LAND_TOLERANCE:
			rotation.y = vel_yaw
			speed = spd
		elif absf(diff) > PI - LAND_TOLERANCE:
			rotation.y = vel_yaw + PI
			speed = -spd
		else:
			clean = false
			rotation.y = vel_yaw
			speed = spd * 0.4
	else:
		rotation.y = body_yaw
		speed = 0.0

	_air_yaw = 0.0
	if not clean:
		_bail()
		return
	if half_turns != 0:
		Game.combo_add("Разворот %d" % (absi(half_turns) * 180), 120 * absi(half_turns))
	_reset_pose()
	if Game.has_combo():
		_grace = land_grace


func _bail() -> void:
	bailed = true
	_bail_timer = 2.3
	_start_ragdoll()
	_finish_tricks()
	_air_yaw = 0.0
	Game.set_slowmo(false)
	Game.combo_drop()
	Game.trick_popup.emit("ПАДЕНИЕ!")
	if _pose:
		_pose.rotation = Vector3(0.0, 0.0, 1.35)


# ---------- Падение с самоката ----------

## Райдер отцепляется от самоката и летит физическим телом: кувыркается, бьётся о землю и стены
func _start_ragdoll() -> void:
	if _rag_on or _rider == null:
		return
	if _rag == null:
		_rag = RigidBody3D.new()
		_rag.top_level = true
		_rag.collision_layer = 2          # прохожие и трюки его не замечают
		_rag.collision_mask = 1
		_rag.mass = 60.0
		_rag.angular_damp = 1.6
		_rag.linear_damp = 0.25
		_rag.continuous_cd = true
		var pm := PhysicsMaterial.new()
		pm.friction = 0.9
		pm.bounce = 0.2
		_rag.physics_material_override = pm
		_rag_shape = CollisionShape3D.new()
		var cap := CapsuleShape3D.new()
		cap.radius = 0.24
		cap.height = 1.5
		_rag_shape.shape = cap
		_rag.add_child(_rag_shape)
		add_child(_rag)
		_rag.add_collision_exception_with(self)
	_rag_shape.disabled = false
	_rag.freeze = false
	_rag.global_transform = Transform3D(global_basis.orthonormalized(), global_position + Vector3.UP * 0.95)
	var fwd := -global_basis.z
	_rag.linear_velocity = Vector3(velocity.x, maxf(velocity.y, 0.0), velocity.z) * 0.85 + Vector3.UP * 3.2 + fwd * 1.5
	# Через руль головой вперёд, с небольшим случайным закрутом
	_rag.angular_velocity = global_basis.x * -randf_range(5.0, 8.0) + Vector3(randf_range(-2, 2), randf_range(-2, 2), randf_range(-2, 2))
	_rider.reparent(_rag, false)
	_rider.position = Vector3(0, -0.95, 0)
	_rider.rotation = Vector3.ZERO
	_rag_on = true
	_rag_t = 0.0


func _stop_ragdoll() -> void:
	_rag_on = false
	_rag.freeze = true
	_rag_shape.disabled = true
	_rider.reparent(_pose, false)
	_rider.position = Vector3.ZERO
	_rider.rotation = Vector3.ZERO
	for n in _legs + _arms:
		n.rotation = Vector3.ZERO


## Встаём: самокат оказывается там, где райдер закончил кувыркаться
func _end_bail() -> void:
	bailed = false
	if _rag_on:
		var at := _rag.global_position
		_stop_ragdoll()
		if at.y > global_position.y - 20.0 and at.distance_to(global_position) < 30.0:
			global_position = at + Vector3(0, -0.12, 0)
			velocity = Vector3.ZERO
			speed = 0.0
			_was_on_floor = false
			airborne = true
	_reset_pose()


func _reset_pose() -> void:
	_air_yaw = 0.0
	_finish_tricks()
	_grab_blend = 0.0
	if _pose:
		_pose.rotation = Vector3.ZERO
		_deck.rotation = Vector3.ZERO
		_bars.rotation = Vector3.ZERO
		_rider.rotation = Vector3.ZERO


# ---------- Геометрия склона ----------

func _plane_forward(n: Vector3) -> Vector3:
	## Переносит горизонтальный курс тела на плоскость склона
	var fh := -global_basis.z
	fh.y = 0.0
	fh = fh.normalized()
	var nh := Vector3(n.x, 0.0, n.z)
	if nh.length() < 0.001:
		return fh
	nh = nh.normalized()
	var side := Vector3.UP.cross(nh)
	var uphill := (Vector3.UP - n * n.y).normalized()
	return (side * fh.dot(side) + uphill * -fh.dot(nh)).normalized()


func _heading_from_plane_dir(d: Vector3, n: Vector3) -> Vector3:
	## Обратное: направление на склоне → горизонтальный курс
	var nh := Vector3(n.x, 0.0, n.z)
	if nh.length() < 0.001:
		var h := Vector3(d.x, 0.0, d.z)
		return h.normalized() if h.length() > 0.001 else Vector3.ZERO
	nh = nh.normalized()
	var side := Vector3.UP.cross(nh)
	var uphill := (Vector3.UP - n * n.y).normalized()
	return (side * d.dot(side) - nh * d.dot(uphill)).normalized()


func _update_heading() -> void:
	var hv := Vector3(velocity.x, 0.0, velocity.z)
	if airborne or grinding:
		if hv.length() > 3.0:
			_heading_yaw = atan2(-hv.x, -hv.z)
	else:
		_heading_yaw = global_rotation.y + (PI if speed < -0.5 else 0.0)


# ---------- Анимация ----------

func _animate(delta: float) -> void:
	if _pose == null:
		return
	# Наклон под поверхность
	var target_up := Vector3.UP if airborne or grinding else _ground_n
	var local_up := (global_basis.inverse() * target_up).normalized()
	var q := Quaternion(Vector3.UP, local_up)
	var k := 4.0 if airborne else 16.0
	_align.quaternion = _align.quaternion.slerp(q, clampf(k * delta, 0.0, 1.0))
	var cur_up := _align.quaternion * Vector3.UP
	_align.position = Vector3.UP * RADIUS - cur_up * RADIUS
	_sparks.emitting = grinding

	if bailed:
		# Руки и ноги болтаются, пока тело кувыркается, и постепенно обмякают
		var f := exp(-_rag_t * 1.1)
		_legs[0].rotation.x = 0.35 + sin(_rag_t * 11.0) * 1.0 * f
		_legs[1].rotation.x = -0.25 + sin(_rag_t * 9.0 + 2.0) * 1.0 * f
		if _arms.size() >= 2:
			_arms[0].rotation.x = 0.6 + sin(_rag_t * 13.0 + 1.0) * 1.3 * f
			_arms[1].rotation.x = -0.4 + sin(_rag_t * 10.0 + 4.0) * 1.3 * f
		return

	var steer := Input.get_axis("turn_right", "turn_left")
	if grinding:
		_pose.rotation.y = lerp_angle(_pose.rotation.y, _grind_stance, 14.0 * delta)
	else:
		_pose.rotation.y = _air_yaw if airborne else 0.0

	# Вращения: дека, руль, всё тело
	_deck.rotation.y = _spin_angle("deck")
	_bars.rotation.y = _spin_angle("bars")
	if _spins.has("body"):
		_pose.rotation.x = _spin_angle("body") * (-1.0 if _spins.body.kind == "front" else 1.0)
	else:
		_pose.rotation.x = lerpf(wrapf(_pose.rotation.x, -PI, PI), 0.0, 10.0 * delta)
	var lean := -steer * (0.25 if grinding else 0.18 * clampf(absf(speed) / 8.0, 0.0, 1.0))
	_pose.rotation.z = lerpf(_pose.rotation.z, 0.0 if airborne else lean, 6.0 * delta)

	# Ноги: на вихре отрываются от деки, в грэбе — по позе, на пустой батарее толкаются
	var leg_front := 0.0
	var leg_back := 0.0
	var body_lean := 0.0
	if _spins.has("deck"):
		var kick := sin(_spins.deck.p * PI)
		leg_front = -0.9 * kick
		leg_back = 0.7 * kick
	elif _grab_blend > 0.0 and _grab_pose != "":
		var g: Dictionary = GRABS[_grab_pose]
		leg_front = g.legs * _grab_blend
		leg_back = g.legs * _grab_blend
		body_lean = g.lean * _grab_blend
	elif battery <= 0.0 and Input.is_action_pressed("push") and not airborne and not grinding:
		leg_back = sin(_push_anim) * 0.7
	_legs[0].rotation.x = lerpf(_legs[0].rotation.x, leg_front, 14.0 * delta)
	_legs[1].rotation.x = lerpf(_legs[1].rotation.x, leg_back, 14.0 * delta)

	# Тело: присед (в воздухе и перед прыжком), в грэбе — поворот вокруг рук на руле
	var crouch := -0.12 if airborne else (-0.1 if grinding else -0.22 * charge_ratio())
	_crouch = lerpf(_crouch, crouch, 12.0 * delta)
	_rider.rotation.x = body_lean
	_rider.position = Vector3(0.0, _crouch, 0.0) + GRAB_PIVOT - Basis(Vector3.RIGHT, body_lean) * GRAB_PIVOT


func _spin_angle(slot: String) -> float:
	if not _spins.has(slot):
		return 0.0
	var sp: Dictionary = _spins[slot]
	return (sp.n - 1 + sp.p) * TAU


# ---------- Модель ----------

func _build_body() -> void:
	var col := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = RADIUS
	col.shape = sphere
	col.position.y = RADIUS
	add_child(col)

	_align = Node3D.new()
	_align.name = "Align"
	add_child(_align)
	_pose = Node3D.new()
	_pose.name = "Pose"
	_pose.position.y = 0.02
	_align.add_child(_pose)

	var parts := RiderModel.build(_pose)
	_deck = parts.deck
	_bars = parts.bars
	_rider = parts.rider
	_legs = parts.legs
	_arms = parts.arms
	_skin = parts.get("skin")

	# Искры из-под деки на грайнде
	_sparks = CPUParticles3D.new()
	_sparks.emitting = false
	_sparks.amount = 28
	_sparks.lifetime = 0.35
	_sparks.local_coords = false
	_sparks.position = Vector3(0, 0.08, 0.1)
	_sparks.direction = Vector3(0, 1, 0.6)
	_sparks.spread = 50.0
	_sparks.initial_velocity_min = 1.5
	_sparks.initial_velocity_max = 4.0
	_sparks.gravity = Vector3(0, -12, 0)
	var spark := BoxMesh.new()
	spark.size = Vector3(0.02, 0.02, 0.07)
	spark.material = Build.unshaded(Color("ffd060"))
	_sparks.mesh = spark
	add_child(_sparks)
