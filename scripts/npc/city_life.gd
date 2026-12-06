class_name CityLife
extends Node3D
## Жизнь города поверх графов, которые даёт уровень:
##   walk_graph — тротуары и площадь (прохожие, курьеры)
##   road_graph — дороги (машины, конная полиция)
## Плюс прокатные самокаты: разряженные «сервис» переставляет подальше.
## Толпа пёстрая: туристы (поодиночке, парами и группами за гидом), местные,
## собачники, полиция на самокатах. Уровень может добавить террасы кафе
## с официантами, людей на лавках и уличного музыканта.

@export var pedestrians := 270          # столько гуляет ночью; днём — меньше на night_share
@export var couriers := 10
@export var police := 2               # конная
@export var scooter_cops := 3
@export var tour_groups := 2          # гид + 5 туристов
@export var night_share := 0.45       # доля людей, которые выходят только вечером (днём их нет)
@export var car_interval := Vector2(25.0, 55.0)
@export var max_cars := 3
@export var scooter_count := 5
@export var service_delay := 25.0

var walk_graph: NavGraph
var road_graph: NavGraph
var scooter_spots: Array[Vector3] = []
var sights: Array[Vector3] = []          # что фотографируют туристы
var cafes: Array = []                    # террасы: [{tables: [Vector3], axis: Vector3, waiter_path: [Vector3], waiters: int}]
var bench_seats: Array = []              # места на лавках: [[позиция, куда смотрит], ...]
var musician_spot := Vector3.INF         # где играет музыкант (смотрит в -Z)

var _edges := []                         # отрезки тротуаров: [узел, узел]
var _night_folk: Array[Node3D] = []      # кто выходит только вечером
var _clock: DayNight
var _roll := 0
var _player: Node3D
var _edge_ends := PackedFloat32Array()   # накопленная длина — чтобы выбирать отрезок пропорционально длине

var _rng := RandomNumberGenerator.new()
var _car_timer := 0.0


func _ready() -> void:
	_rng.seed = 42
	var web := OS.has_feature("web")
	if web:
		pedestrians = mini(pedestrians, 110)  # в браузере толпа вдвое реже
	Walker.sights = sights
	var n := walk_graph.points.size()
	# Люди расселяются ровно по длине тротуаров: на каждый метр — поровну
	var total := 0.0
	for i in n:
		for j in walk_graph.links[i]:
			if j > i:
				total += walk_graph.points[i].distance_to(walk_graph.points[j])
				_edges.append([i, j])
				_edge_ends.append(total)
	var made := 0
	while made < pedestrians:
		var lane := _rng.randf_range(0.3, 1.6) * (1.0 if _rng.randf() < 0.5 else -1.0)
		var w := _walker(Walker.Kind.PEDESTRIAN, lane)
		w.variant = _pick_variant()
		add_child(w)
		made += 1
		var late := _rng.randf() < night_share
		if late:
			_night_folk.append(w)
		# Каждый третий гуляет вдвоём: тот же маршрут, соседняя полоса
		if w.variant in ["", "tourist", "alt_girl"] and _rng.randf() < 0.33:
			var mate := Walker.create(Walker.Kind.PEDESTRIAN, walk_graph, w._cur, _rng.randi(), lane + (0.75 if lane < 0.0 else -0.75))
			mate.start_next = w.start_next
			mate.variant = w.variant
			mate.route_seed = w.route_seed
			mate.buddy = w
			add_child(mate)
			made += 1
			if late:
				_night_folk.append(mate)
	for g in tour_groups:
		var guide := _walker(Walker.Kind.PEDESTRIAN, 0.4)
		guide.variant = "guide"
		add_child(guide)
		if g % 2 == 1:
			_night_folk.append(guide)        # вечерняя экскурсия
		for k in 5:
			var f := Walker.create(Walker.Kind.PEDESTRIAN, walk_graph, guide._cur, _rng.randi(), 0.4 + _rng.randf_range(-1.0, 1.0))
			f.start_next = guide.start_next
			f.variant = "follower"
			f.route_seed = guide.route_seed
			f.pause_chance = guide.pause_chance
			f.buddy = guide
			f.buddy_gap = -(1.2 + k * 0.6)
			add_child(f)
			if g % 2 == 1:
				_night_folk.append(f)
	for i in couriers:
		add_child(_walker(Walker.Kind.COURIER, 0.6))
	for i in scooter_cops:
		add_child(_walker(Walker.Kind.COP, -0.8))

	for c in cafes:
		var cafe := Cafe.new()
		cafe.table_spots.assign(c.tables)
		cafe.seat_axis = c.get("axis", Vector3(0, 0, 1))
		cafe.seed_value = _rng.randi()
		cafe.night_share = night_share
		add_child(cafe)
		_night_folk.append_array(cafe.night_guests)
		var path: Array = c.get("waiter_path", [])
		if path.size() >= 2:
			var wg := NavGraph.new()
			wg.add_polyline(path)
			for i in int(c.get("waiters", 2)):
				var wt := Walker.create(Walker.Kind.PEDESTRIAN, wg, _rng.randi() % wg.points.size(), _rng.randi(), 0.0)
				wt.variant = "waiter"
				add_child(wt)
	for seat in bench_seats:
		if _rng.randf() < 0.8:
			var what: String = ["rest", "rest", "phone", "talk", "eat"][_rng.randi() % 5]
			var sitter := Sitter.create(seat[0], seat[1], what, _rng.randi(), true, 0.45)
			add_child(sitter)
			if _rng.randf() < night_share:
				_night_folk.append(sitter)
			if Props.instance and _rng.randf() < 0.45:
				Props.instance.add_suitcase((seat[0] as Vector3) + (seat[1] as Vector3) * 0.75, _rng.randf() * TAU, _rng)
	if musician_spot != Vector3.INF:
		var m := Musician.new()
		m.name = "Musician"
		m.position = musician_spot
		add_child(m)
	if road_graph:
		var rn := road_graph.points.size()
		for i in police:
			add_child(Walker.create(Walker.Kind.POLICE, road_graph, (i * 7 + 3) % rn, _rng.randi(), 3.0))

	var spots := scooter_spots.duplicate()
	spots.shuffle()
	for i in mini(scooter_count, spots.size()):
		add_child(ScooterPickup.create(spots[i], _rng.randf() * TAU, _rng.randf_range(0.45, 1.0)))

	_car_timer = _rng.randf_range(5.0, 10.0)

	# Время суток: если заезд начался днём, вечерних людей пока нет
	_clock = get_parent().get_node_or_null("DayNight") as DayNight
	if _clock and not _clock.is_night():
		for p in _night_folk:
			p.set_active(false)


## Сколько людей сейчас на улицах (для тестов)
func people_out() -> int:
	var out := 0
	for p in get_tree().get_nodes_in_group("npc") + get_tree().get_nodes_in_group("sitter"):
		if (p as Node3D).visible:
			out += 1
	return out


## Вечером люди выходят, утром расходятся — понемногу и только там, где игрок не видит вблизи
func _shift_crowd() -> void:
	if _clock == null or _night_folk.is_empty():
		return
	if not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group("player") as Node3D
		if _player == null:
			return
	var want := _clock.is_night()
	var pp := _player.global_position
	for i in 8:
		_roll = (_roll + 1) % _night_folk.size()
		var p := _night_folk[_roll]
		if p.visible != want and p.global_position.distance_to(pp) > 32.0:
			p.set_active(want)


## Новый ходок на случайном отрезке тротуара; длинные отрезки выпадают чаще
func _walker(kind: Walker.Kind, lane: float) -> Walker:
	var pick := _rng.randf() * _edge_ends[_edge_ends.size() - 1]
	var e := _edge_ends.bsearch(pick)
	var ab: Array = _edges[mini(e, _edges.size() - 1)]
	var flip := _rng.randf() < 0.5
	var w := Walker.create(kind, walk_graph, ab[1] if flip else ab[0], _rng.randi(), lane)
	w.start_next = ab[0] if flip else ab[1]
	return w


func _pick_variant() -> String:
	## Доли типажей в толпе
	var r := _rng.randf()
	if r < 0.11:
		return "alt_girl"
	if r < 0.18:
		return "grandpa_tweed"
	if r < 0.25:
		return "grandpa_cap"
	if r < 0.50:
		return "tourist"
	if r < 0.59:
		return "dog_owner"
	return ""


func _process(delta: float) -> void:
	_shift_crowd()
	if road_graph:
		_car_timer -= delta
		if _car_timer <= 0.0:
			_car_timer = _rng.randf_range(car_interval.x, car_interval.y)
			if get_tree().get_nodes_in_group("car").size() < max_cars:
				spawn_car()

	for p in get_tree().get_nodes_in_group("scooter_pickup"):
		var sp := p as ScooterPickup
		if sp.dead_time > service_delay and not scooter_spots.is_empty():
			sp.relocate(_free_spot(), _rng.randf() * TAU, _rng.randf_range(0.6, 1.0))


func spawn_car() -> Car:
	var c := Car.create(road_graph, _rng)
	add_child(c)
	return c


func _free_spot() -> Vector3:
	var players := get_tree().get_nodes_in_group("player")
	var best := scooter_spots[0]
	var best_d := -1.0
	for s in scooter_spots:
		var d := 1e9
		for p in players:
			d = minf(d, (p as Node3D).global_position.distance_to(s))
		for q in get_tree().get_nodes_in_group("scooter_pickup"):
			d = minf(d, (q as Node3D).global_position.distance_to(s) * 2.0)
		d += _rng.randf() * 10.0
		if d > best_d:
			best_d = d
			best = s
	return best
