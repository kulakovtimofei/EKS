class_name Walker
extends Node3D
## NPC, который ходит по графу маршрутов:
##   прохожие — по тротуарам и площади, каждый в своей «полосе» тротуара;
##   курьеры «Хвать» — по тем же тротуарам, но быстро и сами объезжают людей;
##   конная полиция — по дорогам у обочины, останавливается перед помехой;
##   полиция на самокатах — патрулирует тротуары, после наезда на людей гонится.
## Прохожие живые: останавливаются поглазеть, фотографируют виды, ходят парами
## и группами за гидом, выгуливают собак, отскакивают от самоката, оборачиваются
## на трюки, а сбитые — грозят кулаком.
## Если в NPC врезаться на скорости — оба падают.

enum Kind { PEDESTRIAN, COURIER, POLICE, COP }

const KIND_NAMES := ["pedestrian", "courier", "police", "police"]
const HIT_STRENGTH := [1.0, 1.4, 3.0, 3.0]
const RADIUS := [0.35, 0.6, 1.1, 0.6]
const STOMP_HEIGHT := [0.9, 0.9, 1.6, 0.9]   # выше этого над землёй — считается «сверху»

const CLOSE := 12.0           # ближе — живём каждый кадр
const NEAR := 28.0            # до сюда — через кадр, с анимацией (совпадает с NpcBake.NEAR_END);
                              # дальше рисуется один неподвижный меш: шаг раз в 4 кадра, без анимации
const FAR := 90.0             # ещё дальше их не видно: шаг раз в 12 кадров
const CHASE_TIME := 12.0
const CHASE_SPEED := 9.0
const CHASE_RANGE := 55.0
const ARREST_TIME := 2.6      # сколько длится сцена со штрафом
const FINE := 500
## Что полицейский говорит, пока пишет штраф
const SCOLDING := ["Здесь люди ходят!", "Ограничение — 5 км/ч!", "Мама знает, чем ты занят?", "Куда летишь?!", "Права покажи!"]

## Достопримечательности — туристы останавливаются и снимают их (задаёт уровень)
static var sights: Array[Vector3] = []

static var _player: Scooter
static var _ppos := Vector3.INF      # где игрок в этом кадре
static var _frame := -1
static var _cars: Array = []
static var _crowd: Array = []

var kind: Kind = Kind.PEDESTRIAN
var graph: NavGraph
var lane := 0.0                  # смещение вправо от оси маршрута
var speed := 1.3
var variant := ""                # типаж прохожего: "", alt_girl, grandpa_tweed, grandpa_cap, tourist, guide, waiter, dog_owner
var buddy: Walker                # с кем идём рядом (пара) или за кем (группа)
var buddy_gap := 0.0             # на сколько метров держаться впереди (+) или позади (−) спутника
var route_seed := 0              # у спутников одинаковый — тогда и маршрут одинаковый
var pause_chance := -1.0         # шанс остановиться на перекрёстке; <0 — по типажу

var _rng := RandomNumberGenerator.new()
var _route_rng := RandomNumberGenerator.new()
var _parts := {}
var _cur := 0
var _prev := -1
var _next := 0
var _wait := 0.0
var _idle := ""                  # чем заняты на остановке: phone, photo, look
var _phase := 0.0
var _knocked := 0.0
var _hit_cooldown := 0.0
var _dodge := Vector3.ZERO
var _cur_speed := 0.0
var _skip := 0
var _alert := 0.8                # шанс вовремя отскочить от самоката
var _curious := 0.45             # шанс остановиться посмотреть на трюк
var _react_cool := 0.0
var _watch := 0.0                # смотрим на игрока
var _watch_pose := ""
var _angry := 0.0                # грозим кулаком после падения
var _arm_fixed: Array = [NAN, NAN]
var _dog := {}
var _dog_side := 1.0
var _dog_phase := 0.0
var _leash: MeshInstance3D
var _bark: Label3D
var _bark_t := 0.0
var _chase := 0.0
var _crime_cool := 0.0
var _arrest := 0.0               # идёт сцена со штрафом, осталось секунд
var _fined := false
var _area: Area3D
var _placed := false
var _scold := ""
var _skin: RiderSkin
var _skin_on := true
var start_next := -1             # если задан — стартуем на отрезке _cur → start_next (ровное расселение)
var _say: Label3D


static func create(k: Kind, g: NavGraph, start_node: int, seed_value: int, lane_offset: float) -> Walker:
	var w := Walker.new()
	w.kind = k
	w.graph = g
	w.lane = lane_offset
	w._rng.seed = seed_value
	w.route_seed = seed_value
	w._cur = start_node
	return w


func radius() -> float:
	return RADIUS[kind]


func is_chasing() -> bool:
	return _chase > 0.0


func _ready() -> void:
	add_to_group("npc")
	_route_rng.seed = route_seed
	match kind:
		Kind.PEDESTRIAN:
			var model := "tourist" if variant == "follower" else ("" if variant == "dog_owner" else variant)
			_parts = NpcCharacters.build(model, self, _rng)
			var chance := 0.12
			match variant:
				"grandpa_cap":
					speed = _rng.randf_range(0.45, 0.65)      # шаркает
					_alert = 0.25
				"grandpa_tweed":
					speed = _rng.randf_range(0.8, 1.0)        # прогуливается
					_alert = 0.5
				"alt_girl": speed = _rng.randf_range(1.1, 1.4)
				"tourist", "follower":
					speed = _rng.randf_range(0.8, 1.2)
					chance = 0.4                               # глазеют на каждом углу
					_alert = 0.6
					_curious = 0.8
					if Props.instance and _rng.randf() < 0.45:
						# Катит за собой чемодан; собьют — возмутится
						Props.instance.attach(Props.instance.add_suitcase(Vector3.ZERO, 0.0, _rng), self)
				"guide":
					speed = 1.0
					chance = 0.35
				"waiter":
					speed = _rng.randf_range(1.5, 1.9)
					chance = 1.0                               # у каждого столика
					_curious = 0.0
				"dog_owner":
					speed = _rng.randf_range(0.8, 1.2)
					_add_dog()
				_: speed = _rng.randf_range(0.9, 1.7)
			if pause_chance < 0.0:
				pause_chance = chance
		Kind.COURIER:
			_parts = NpcModels.courier(self, _rng)
			speed = _rng.randf_range(4.5, 6.0)
		Kind.POLICE:
			_parts = NpcModels.police_horse(self, _rng)
			speed = 1.8
		Kind.COP:
			_parts = NpcModels.scooter_cop(self, _rng)
			speed = _rng.randf_range(3.0, 3.8)
			Game.npc_hit.connect(_on_crime)
	if buddy:
		speed = buddy.speed
	_arm_fixed = _parts.get("arm_fixed", [NAN, NAN])
	NpcBake.flatten(self)
	_bake_far()

	_phase = _rng.randf() * TAU
	_skip = _rng.randi() % 20         # чтобы дальние не шагали все в один кадр
	_next = start_next if start_next >= 0 else graph.next_from(_cur, -1, _route_rng)
	# Стартуем где-то посередине ребра
	var a := _lane_point(_cur)
	var b := _lane_point(_next)
	var d := b - a
	global_position = a.lerp(b, _route_rng.randf())
	if d.length() > 0.01:
		rotation.y = atan2(-d.x, -d.z)
		# Группа стартует в хвосте за гидом, но не дальше начала своего отрезка — иначе окажется вне тротуара
		var back := minf(-buddy_gap, (global_position - a).length())
		global_position -= d.normalized() * maxf(0.0, back)
	_cur_speed = speed

	var area := Area3D.new()
	area.collision_layer = 0
	area.collision_mask = 1
	area.monitorable = false
	var col := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	match kind:
		Kind.PEDESTRIAN: sh.size = Vector3(0.6, 1.8, 0.5)
		Kind.COURIER: sh.size = Vector3(0.7, 1.8, 1.6)
		Kind.POLICE: sh.size = Vector3(0.9, 2.6, 2.2)
		Kind.COP: sh.size = Vector3(0.7, 1.9, 1.1)
	col.shape = sh
	col.position.y = sh.size.y * 0.5
	area.add_child(col)
	add_child(area)
	area.body_entered.connect(_on_body)
	_area = area


## Дальний вид: весь человек одним неподвижным мешем в позе «на полушаге»
func _bake_far() -> void:
	var legs: Array = _parts.get("legs", [])
	var arms: Array = _parts.get("arms", [])
	if variant == "alt_girl" and _parts.has("skin"):
		# Вблизи — модель со скелетом, издалека — упрощённая фигурка
		_skin = _parts.skin
		for mi in _skin.find_children("*", "MeshInstance3D", true, false):
			(mi as MeshInstance3D).visibility_range_end = NpcBake.NEAR_END
		var far := Node3D.new()
		add_child(far)
		NpcCharacters.alt_girl(far, _rng, true)
		NpcBake.flatten(far)
		NpcBake.collapse(far, false)
		(far.get_child(far.get_child_count() - 1) as MeshInstance3D).visibility_range_begin = NpcBake.NEAR_END
		return
	var walks := kind == Kind.PEDESTRIAN and legs.size() >= 2 and arms.size() >= 2
	if walks:
		legs[0].rotation.x = 0.4
		legs[1].rotation.x = -0.4
	for i in mini(arms.size(), 2):
		arms[i].rotation.x = (0.3 if i == 1 else -0.3) if is_nan(_arm_fixed[i]) else float(_arm_fixed[i])
	NpcBake.collapse(self)
	if not _dog.is_empty():
		NpcBake.collapse(_dog.root, true, 18.0)


func _on_body(body: Node3D) -> void:
	if not body is Scooter or _hit_cooldown > 0.0:
		return
	var p := body as Scooter
	_hit_cooldown = 1.5
	# Упал на человека сверху — не падаем сами, а отскакиваем, как от батута
	if p.airborne and not p.bailed and p.velocity.y < -0.5 and p.global_position.y > global_position.y + STOMP_HEIGHT[kind]:
		p.bounce_off()
		Game.combo_add("По головам", 200)
		Game.npc_hit.emit(KIND_NAMES[kind])      # тряска камеры; полиция это видит
		if kind != Kind.POLICE:
			knock()
		return
	_crime_cool = 8.0                # своё же столкновение погоню не начинает
	if kind == Kind.POLICE or kind == Kind.COP:
		# Полиция не сбивает, а снимает с самоката и выписывает штраф
		if p.arrest(self, ARREST_TIME):
			_start_arrest(p)
		return
	# Человек от удара падает, райдер только теряет скорость
	var hard := absf(p.speed) > 1.5 or p.airborne
	p.on_npc_hit(KIND_NAMES[kind], HIT_STRENGTH[kind])
	if hard:
		knock()


## Вышел на улицу / ушёл домой (днём людей меньше, ночью больше)
func set_active(on: bool) -> void:
	visible = on
	set_process(on)
	_area.set_deferred("monitoring", on)


## У прохожего выбили чемодан из рук
func lost_stuff() -> void:
	if kind == Kind.PEDESTRIAN and _knocked <= 0.0:
		_angry = 2.4
		_wait = 0.0
		_watch = 0.0


func knock() -> void:
	if _knocked > 0.0:
		return
	_knocked = 2.5
	_watch = 0.0
	_wait = 0.0
	var body: Node3D = _parts.body
	var tw := create_tween()
	tw.tween_property(body, "rotation:x", 1.45, 0.25).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_interval(1.6)
	tw.tween_property(body, "rotation:x", 0.0, 0.5)


func _lane_point(i: int) -> Vector3:
	var a := graph.points[_cur]
	var b := graph.points[_next]
	var dir := b - a
	dir.y = 0.0
	if dir.length() < 0.01:
		return graph.points[i]
	return graph.points[i] + dir.normalized().cross(Vector3.UP) * lane


## Общие на всех списки обновляются раз в кадр, а не в каждом прохожем
static func _refresh(tree: SceneTree) -> void:
	var f := Engine.get_process_frames()
	if f == _frame:
		return
	_frame = f
	_cars = tree.get_nodes_in_group("car")
	_crowd = tree.get_nodes_in_group("npc")
	if not is_instance_valid(_player):
		_player = tree.get_first_node_in_group("player") as Scooter
	_ppos = _player.global_position if is_instance_valid(_player) else Vector3.INF


func _process(delta: float) -> void:
	if Engine.get_process_frames() != _frame:
		_refresh(get_tree())
	var pd := INF
	if _ppos != Vector3.INF:
		var my := position
		pd = Vector2(my.x - _ppos.x, my.z - _ppos.z).length()
	var near := pd < NEAR
	if _skin and near != _skin_on:
		_skin_on = near
		_skin.set_process(near)          # кости дальних не двигаем
	if pd > CLOSE and delta < 0.05 and _chase <= 0.0 and _arrest <= 0.0:
		# Чем дальше от игрока, тем реже шагаем; совсем далёкие ещё и не машут руками
		var every := 2 if near else (4 if pd < FAR else 12)
		_skip += 1
		if _skip % every != 0:
			return
		delta *= every
	var pl := _player if _ppos != Vector3.INF else null
	if _arrest > 0.0:
		_arrest_step(delta, pl)
		return

	_hit_cooldown = maxf(0.0, _hit_cooldown - delta)
	_react_cool = maxf(0.0, _react_cool - delta)
	_crime_cool = maxf(0.0, _crime_cool - delta)
	if _knocked > 0.0:
		_knocked -= delta
		if _knocked <= 0.0 and kind == Kind.PEDESTRIAN and pl and pd < 25.0:
			_angry = 2.2
		return
	if _chase > 0.0:
		_chase_step(delta, pl, pd)
		return
	_dodge = _dodge.move_toward(Vector3.ZERO, delta * 3.0)
	if kind != Kind.POLICE:
		_dodge_cars()

	if pl == null:
		_angry = 0.0
		_watch = 0.0
	if _angry > 0.0:
		# Встал и грозит кулаком вслед
		_angry -= delta
		_face(pl.global_position, delta)
		_pose(delta, 0.0, 2.3 + sin(_angry * 16.0) * 0.35, near)
		_update_dog(delta, near, pl, pd)
		return
	if _watch > 0.0:
		_watch -= delta
		_face(pl.global_position, delta)
		if _watch_pose == "film":
			_pose(delta, 0.2, 1.5, near)
		else:
			var up := 2.6 + sin(_watch * 12.0) * 0.25
			_pose(delta, up, up, near)
		_update_dog(delta, near, pl, pd)
		return
	if kind == Kind.PEDESTRIAN and pl and pd < 10.0:
		_react_to_player(pl, pd)

	if _wait > 0.0 and _dodge == Vector3.ZERO:
		_wait -= delta
		_idle_pose(delta, near)
		_update_dog(delta, near, pl, pd)
		return

	var target := _lane_point(_next)
	var to := target - global_position
	to.y = 0.0
	if to.length() < 0.7:
		_advance()
		return
	var fwd := to.normalized()
	var want := speed
	var steer := Vector3.ZERO
	match kind:
		Kind.COURIER, Kind.COP:
			var r := _avoid_people(fwd, 4.5, 1.4)
			steer = r.steer
			want = r.speed
		Kind.POLICE:
			want = _avoid_people(fwd, 5.0, 1.8).speed
		Kind.PEDESTRIAN:
			if is_instance_valid(buddy):
				want = _keep_with_buddy(fwd, want)

	_cur_speed = move_toward(_cur_speed, want, 6.0 * delta)
	var step := (fwd + steer).normalized() * _cur_speed + _dodge
	global_position += step * delta
	global_position.y = move_toward(global_position.y, target.y, 4.0 * delta)   # всегда возвращаемся на землю
	if step.length() > 0.1:
		rotation.y = lerp_angle(rotation.y, atan2(-step.x, -step.z), clampf(6.0 * delta, 0.0, 1.0))
	if near:
		_animate(delta, step.length())
	_update_dog(delta, near, pl, pd)


func _advance() -> void:
	_prev = _cur
	_cur = _next
	_next = graph.next_from(_cur, _prev, _route_rng)
	if kind == Kind.PEDESTRIAN and _route_rng.randf() < pause_chance:
		_wait = _route_rng.randf_range(1.0, 4.0)
		var roll := _route_rng.randf()
		_idle = ""
		match variant:
			"tourist", "follower": _idle = "photo" if roll < 0.7 else "look"
			"guide": _idle = "talk"
			"waiter": _idle = "serve"
			"grandpa_cap", "grandpa_tweed", "dog_owner": _idle = "look"
			_: _idle = "phone" if roll < 0.4 else ("look" if roll < 0.7 else "")


# ---------- Спутники ----------

## Подстраиваем скорость, чтобы идти рядом (или на своём месте в группе)
func _keep_with_buddy(fwd: Vector3, want: float) -> float:
	var rel := buddy.global_position - global_position
	rel.y = 0.0
	if rel.length() > 14.0:
		return want                      # разошлись — идём сами
	var along := rel.dot(fwd) + buddy_gap
	if buddy._wait > 0.0 and along < 0.4:
		_wait = maxf(_wait, 0.3)         # спутник встал — встаём тоже
		_idle = buddy._idle if variant != "follower" else "photo"
	return want * clampf(1.0 + along * 0.5, 0.5, 1.6)


# ---------- Реакции на игрока ----------

func _react_to_player(pl: Scooter, pd: float) -> void:
	if _react_cool > 0.0:
		return
	var r := global_position - pl.global_position
	r.y = 0.0
	var v := Vector3(pl.velocity.x, 0.0, pl.velocity.z)
	var vs := v.length()
	if vs > 4.0 and not pl.bailed:
		# Самокат летит прямо на нас и вот-вот заденет — отскакиваем вбок
		var t := r.dot(v) / (vs * vs)
		if t > 0.0 and t < 0.75:
			var miss := r - v * t
			if miss.length() < 1.1:
				_react_cool = 1.2
				if _rng.randf() < _alert:
					var away := miss.normalized() if miss.length() > 0.05 else v.cross(Vector3.UP).normalized() * (1.0 if _rng.randf() < 0.5 else -1.0)
					_dodge = away * 4.0
					_wait = 0.0
				return
	if pl.is_doing_trick() and pd > 2.0:
		_react_cool = 6.0
		if _rng.randf() < _curious:
			_watch = _rng.randf_range(1.2, 2.4)
			_watch_pose = "film" if _rng.randf() < 0.5 else "cheer"


func _face(point: Vector3, delta: float) -> void:
	var d := point - global_position
	if Vector2(d.x, d.z).length() > 0.1:
		rotation.y = lerp_angle(rotation.y, atan2(-d.x, -d.z), clampf(8.0 * delta, 0.0, 1.0))


# ---------- Полиция на самокате ----------

func _on_crime(_what: String) -> void:
	if _chase > 0.0 or _crime_cool > 0.0 or _knocked > 0.0 or not is_instance_valid(_player):
		return
	if global_position.distance_to(_player.global_position) > CHASE_RANGE:
		return
	_chase = CHASE_TIME
	Game.trick_popup.emit("ПОЛИЦИЯ НА ХВОСТЕ!")


func _chase_step(delta: float, pl: Scooter, pd: float) -> void:
	_chase -= delta
	var lamp: MeshInstance3D = _parts.lamp
	lamp.visible = int(_chase * 8.0) % 2 == 0
	if pl == null or pd > CHASE_RANGE * 1.4 or _chase <= 0.0:
		if pl and _chase <= 0.0:
			Game.trick_popup.emit("ОТОРВАЛСЯ! +300")
			Game.add_score(300)
		_end_chase()
		return
	var to := pl.global_position - global_position
	to.y = 0.0
	var fwd := to.normalized()
	_cur_speed = move_toward(_cur_speed, CHASE_SPEED, 7.0 * delta)
	global_position += fwd * _cur_speed * delta
	global_position.y = move_toward(global_position.y, 0.0, 3.0 * delta)
	rotation.y = lerp_angle(rotation.y, atan2(-fwd.x, -fwd.z), clampf(7.0 * delta, 0.0, 1.0))


# ---------- Штраф ----------

func _start_arrest(_p: Scooter) -> void:
	_arrest = ARREST_TIME
	_fined = false
	_placed = false
	_knocked = 0.0
	_scold = SCOLDING[randi() % SCOLDING.size()]
	_end_chase()
	# Остальные патрульные погоню прекращают
	for n in _crowd:
		var w := n as Walker
		if is_instance_valid(w) and w != self and w._chase > 0.0:
			w._end_chase()
	if kind == Kind.COP:
		(_parts.lamp as MeshInstance3D).visible = true
		(_parts.pad as MeshInstance3D).visible = true
	if _say == null:
		_say = Label3D.new()
		_say.font_size = 44
		_say.pixel_size = 0.005
		_say.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_say.no_depth_test = true
		_say.modulate = Color("ffffff")
		_say.outline_modulate = Color("10204a")
		_say.outline_size = 14
		add_child(_say)
	_say.position = Vector3(0, 3.1 if kind == Kind.POLICE else 2.25, 0)
	_say.text = "СТОЯТЬ!"
	_say.visible = true


## Высота земли под точкой (чтобы никто не повис в воздухе)
func _ground_y(at: Vector3, fallback: float) -> float:
	var q := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 1.5, at + Vector3.DOWN * 8.0)
	if is_instance_valid(_player):
		q.exclude = [_player.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return (hit.position as Vector3).y if not hit.is_empty() else fallback


func _arrest_step(delta: float, pl: Scooter) -> void:
	if pl == null or not pl.arrested:
		_finish_arrest()
		return
	# Сцена начинается, когда задержанный стоит на земле
	if not _placed:
		if not pl.is_on_floor():
			return
		_placed = true
		if kind == Kind.COP:
			# Встаёт в двух шагах перед задержанным, на землю
			var fwd := -pl.global_basis.z
			fwd.y = 0.0
			var spot := pl.global_position + fwd.normalized() * 1.8
			spot.y = _ground_y(spot, pl.global_position.y)
			create_tween().tween_property(self, "global_position", spot, 0.25).set_trans(Tween.TRANS_QUAD)
	_arrest -= delta
	var t := ARREST_TIME - _arrest
	_face(pl.global_position, delta)
	# Сначала отчитывает, потом протягивает штраф
	var handing := t > ARREST_TIME * 0.55
	_say.text = ("ШТРАФ −%d!" % FINE) if handing else _scold
	_say.scale = Vector3.ONE * (1.0 + 0.08 * sin(t * 12.0))
	if handing and not _fined:
		_fined = true
		Game.trick_popup.emit("ШТРАФ −%d" % FINE)
		Game.add_score(-FINE)
	if kind == Kind.COP:
		var k := smoothstep(0.0, 0.3, t) * smoothstep(0.0, 0.3, _arrest)       # сошёл с самоката … вернулся
		var rider: Node3D = _parts.rider
		rider.position = Vector3(0.0, 0.17, 0.06).lerp(Vector3(0.85, 0.0, -0.45), k)
		var arms: Array = _parts.arms
		var a := clampf(12.0 * delta, 0.0, 1.0)
		if handing:
			arms[0].rotation.x = lerpf(arms[0].rotation.x, 1.55 * k + 1.0 * (1.0 - k), a)   # протягивает штраф
			arms[1].rotation.x = lerpf(arms[1].rotation.x, 0.2 * k + 1.0 * (1.0 - k), a)
		else:
			arms[0].rotation.x = lerpf(arms[0].rotation.x, 1.15, a)                          # блокнот
			arms[1].rotation.x = lerpf(arms[1].rotation.x, 2.2 + sin(t * 18.0) * 0.3, a)     # грозит пальцем
	if _arrest <= 0.0:
		_finish_arrest()


func _finish_arrest() -> void:
	_arrest = 0.0
	if _say:
		_say.visible = false
	_crime_cool = 14.0
	_hit_cooldown = 3.0              # не хватает сразу же второй раз
	if kind == Kind.COP:
		(_parts.rider as Node3D).position = Vector3(0.0, 0.17, 0.06)
		(_parts.pad as MeshInstance3D).visible = false
		_cur = graph.nearest(global_position)
		_prev = -1
		_next = graph.next_from(_cur, -1, _route_rng)


func _end_chase() -> void:
	if kind != Kind.COP:
		return
	_chase = 0.0
	_crime_cool = 8.0
	(_parts.lamp as MeshInstance3D).visible = true
	# Возвращаемся на маршрут с ближайшего узла
	_cur = graph.nearest(global_position)
	_prev = -1
	_next = graph.next_from(_cur, -1, _route_rng)


# ---------- Помехи ----------

func _avoid_people(fwd: Vector3, look: float, half_width: float) -> Dictionary:
	## Смотрит вперёд: кто в коридоре — объезжаем (курьер) или тормозим (полиция)
	var right := fwd.cross(Vector3.UP)
	var steer := Vector3.ZERO
	var spd := speed
	var others := _crowd.duplicate()
	if is_instance_valid(_player):
		others.append(_player)
	for n in others:
		if n == self or not is_instance_valid(n):
			continue
		var other := n as Node3D
		var d := other.global_position - global_position
		d.y = 0.0
		var ahead := d.dot(fwd)
		if ahead <= 0.0 or ahead > look:
			continue
		var side := d.dot(right)
		var r := half_width + ((other as Walker).radius() if other is Walker else 0.5)
		if absf(side) > r:
			continue
		var urgency := 1.0 - ahead / look
		if kind == Kind.COURIER or kind == Kind.COP:
			# Уходим в сторону, противоположную человеку
			var s := -1.0 if side > 0.0 else 1.0
			steer += right * s * (0.6 + urgency * 1.6)
			if ahead < 1.6:
				spd = minf(spd, 1.5)
			else:
				spd = minf(spd, speed * (0.55 + 0.45 * (1.0 - urgency)))
		else:
			spd = 0.0 if ahead < look * 0.6 else minf(spd, speed * 0.4)
	return {"steer": steer, "speed": spd}


func _dodge_cars() -> void:
	for c in _cars:
		if not is_instance_valid(c):
			continue
		var car := c as Node3D
		var d := global_position - car.global_position
		d.y = 0.0
		if d.length() < 6.0:
			# Уже отбежал от своей дорожки достаточно — дальше в сторону не уходим
			if NavGraph._seg_dist(global_position, _lane_point(_cur), _lane_point(_next)) > 2.0:
				_dodge = Vector3.ZERO
				continue
			var side := car.global_basis.x
			var s := signf(d.dot(side))
			if s == 0.0:
				s = 1.0
			_dodge = side * s * 3.0
			_wait = 0.0


# ---------- Собака ----------

func _add_dog() -> void:
	_dog = NpcModels.dog(self, _rng)
	var d: Node3D = _dog.root
	d.top_level = true
	_dog_side = 1.0 if _rng.randf() < 0.5 else -1.0
	_leash = MeshInstance3D.new()
	var lm := BoxMesh.new()
	lm.size = Vector3(0.015, 0.015, 1.0)
	_leash.mesh = lm
	_leash.material_override = Build.unshaded(Color("202020"))
	_leash.top_level = true
	add_child(_leash)
	_bark = Label3D.new()
	_bark.text = "ГАВ!"
	_bark.font_size = 64
	_bark.pixel_size = 0.006
	_bark.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_bark.modulate = Color("ffe600")
	_bark.outline_size = 12
	_bark.visible = false
	_bark.top_level = true
	add_child(_bark)


func _update_dog(delta: float, near: bool, pl: Scooter, pd: float) -> void:
	if _dog.is_empty():
		return
	var d: Node3D = _dog.root
	var fwd := -global_basis.z
	var right := global_basis.x
	var home := global_position + right * 0.75 * _dog_side + fwd * 0.9
	if not near:
		d.global_position = home
		d.rotation.y = rotation.y
		_leash.visible = false
		return
	var excited := pl != null and pd < 7.0 and absf(pl.speed) > 3.0 and _knocked <= 0.0
	var goal := home
	if excited:
		# Рвётся к самокату, насколько пускает поводок
		var to_pl := pl.global_position - global_position
		to_pl.y = 0.0
		goal = global_position + to_pl.normalized() * 1.5
	var before := d.global_position
	var to := goal - before
	to.y = 0.0
	var dist := to.length()
	var run := minf(dist * 4.0, speed * 2.5 + 2.0)
	d.global_position = before + (to / maxf(dist, 0.001)) * run * delta
	d.global_position.y = global_position.y + (absf(sin(_bark_t * 14.0)) * 0.12 if excited else 0.0)
	var look := (pl.global_position - before) if excited else to
	if Vector2(look.x, look.z).length() > 0.05:
		d.rotation.y = lerp_angle(d.rotation.y, atan2(-look.x, -look.z), clampf(8.0 * delta, 0.0, 1.0))
	# Лапы, хвост
	_dog_phase += delta * (run * 9.0 + 1.0)
	var swing := sin(_dog_phase) * clampf(run * 0.5, 0.0, 0.7)
	var legs: Array = _dog.legs
	for i in 4:
		(legs[i] as Node3D).rotation.x = swing * (1.0 if i == 0 or i == 3 else -1.0)
	(_dog.tail as Node3D).rotation.z = sin(_dog_phase * (2.0 if excited else 0.8)) * 0.6
	# Лай
	_bark_t += delta
	_bark.visible = excited and fmod(_bark_t, 0.7) < 0.3
	if _bark.visible:
		_bark.global_position = d.global_position + Vector3.UP * 0.9
	# Поводок от руки хозяина к ошейнику
	var hand := global_position + right * 0.3 * _dog_side + Vector3.UP * 0.85
	var neck := d.global_position + Vector3.UP * 0.42 * d.scale.y
	var span := neck - hand
	_leash.visible = span.length() > 0.05
	if _leash.visible:
		_leash.global_position = (hand + neck) * 0.5
		_leash.look_at(neck, Vector3.UP)
		_leash.scale = Vector3(1, 1, span.length())


# ---------- Анимация ----------

## Руки в заданную позу (рад: + вперёд и вверх), ноги ровно. Занятая рука остаётся как есть.
func _pose(delta: float, arm_left: float, arm_right: float, near: bool) -> void:
	if not near:
		return
	var legs: Array = _parts.get("legs", [])
	var arms: Array = _parts.get("arms", [])
	if _parts.has("no_walk") or legs.size() < 2 or arms.size() < 2:
		return
	var k := clampf(10.0 * delta, 0.0, 1.0)
	legs[0].rotation.x = lerpf(legs[0].rotation.x, 0.0, k)
	legs[1].rotation.x = lerpf(legs[1].rotation.x, 0.0, k)
	var want := [arm_left, arm_right]
	for i in 2:
		var a: float = want[i] if is_nan(_arm_fixed[i]) else _arm_fixed[i]
		arms[i].rotation.x = lerpf(arms[i].rotation.x, a, k)
	(_parts.body as Node3D).position.y = 0.0


func _idle_pose(delta: float, near: bool) -> void:
	match _idle:
		"phone":
			_pose(delta, 0.0, 1.15, near)                        # уткнулся в телефон
		"photo":
			# Снимает ближайшую достопримечательность
			var best := Vector3.INF
			for s in sights:
				if best == Vector3.INF or s.distance_squared_to(global_position) < best.distance_squared_to(global_position):
					best = s
			if best != Vector3.INF and best.distance_to(global_position) < 60.0:
				_face(best, delta * 0.5)
			_pose(delta, 1.45, 1.5, near)
		"look":
			rotation.y += sin(_wait * 1.7) * 0.6 * delta           # озирается
			_pose(delta, 0.0, 0.0, near)
		"talk":
			_pose(delta, 0.6 + sin(_wait * 5.0) * 0.4, 0.0, near)  # гид рассказывает
		"serve":
			_pose(delta, 0.0, 0.8, near)                         # ставит на стол
		_:
			_pose(delta, 0.0, 0.0, near)


func _animate(delta: float, moving_speed: float) -> void:
	var legs: Array = _parts.get("legs", [])
	var arms: Array = _parts.get("arms", [])
	if moving_speed > 0.05:
		_phase += delta * (moving_speed * 4.0 if kind != Kind.COURIER else 8.0)
	var swing := sin(_phase) * (0.5 if moving_speed > 0.05 else 0.0)
	match kind:
		Kind.PEDESTRIAN:
			var stride := 0.45 if variant == "grandpa_cap" else 1.0
			legs[0].rotation.x = swing * stride
			legs[1].rotation.x = -swing * stride
			arms[0].rotation.x = -swing * 0.8 if is_nan(_arm_fixed[0]) else float(_arm_fixed[0])
			arms[1].rotation.x = swing * 0.8 if is_nan(_arm_fixed[1]) else float(_arm_fixed[1])
			(_parts.body as Node3D).position.y = absf(sin(_phase)) * 0.04 * stride if moving_speed > 0.05 else 0.0
		Kind.COURIER:
			var pedal := sin(_phase) * 0.5 if moving_speed > 0.3 else 0.0
			legs[0].rotation.x = -0.9 + pedal
			legs[1].rotation.x = -0.9 - pedal
		Kind.POLICE:
			for i in legs.size():
				legs[i].rotation.x = sin(_phase + (PI if i % 3 == 0 else 0.0)) * (0.35 if moving_speed > 0.1 else 0.0)
			(_parts.neck as Node3D).rotation.x = -0.6 + sin(_phase * 2.0) * 0.05
		Kind.COP:
			arms[0].rotation.x = 1.0
			arms[1].rotation.x = 1.0
