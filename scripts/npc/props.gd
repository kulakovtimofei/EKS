class_name Props
extends Node3D
## Уличные мелочи.
## 1) То, что разлетается от самоката: чемоданы туристов (стоят рядом или катятся
##    за хозяином), дорожные конусы, коробки у магазинов, штендеры кафе, урны,
##    мешки с мусором, цветочные горшки. Задел на скорости — предмет улетает,
##    полежит и вернётся на место, когда отъедешь. Самокат они не тормозят.
## 2) Площадки раздельного сбора мусора: пять цветных баков в ряд (бумага, пластик,
##    стекло, органика, остальное). Твёрдые — можно запрыгнуть и ехать по крышкам.
## Каждый вид мелочей рисуется одним вызовом (MultiMesh), сколько бы их ни было.

static var instance: Props

const KINDS := {
	"suitcase": {"name": "Чемодан в полёт", "points": 80, "r": 0.5, "h": 1.0, "crime": true},
	"cone":     {"name": "Конус сбит", "points": 40, "r": 0.4, "h": 0.6, "crime": false},
	"box":      {"name": "Коробки вразлёт", "points": 50, "r": 0.55, "h": 0.8, "crime": false},
	"sign":     {"name": "Меню на асфальте", "points": 60, "r": 0.5, "h": 0.9, "crime": false},
	"bin":      {"name": "Урна опрокинута", "points": 50, "r": 0.45, "h": 0.9, "crime": false},
	"bag":      {"name": "Мусор по ветру", "points": 40, "r": 0.45, "h": 0.5, "crime": false},
	"pot":      {"name": "Горшок вдребезги", "points": 50, "r": 0.4, "h": 0.7, "crime": false},
	"candle":   {"name": "Свеча погасла", "points": 60, "r": 0.62, "h": 1.0, "crime": false},
}
const CASE_COLORS := [Color("d83a3a"), Color("2a6ad8"), Color("f0c030"), Color("2a2a30"), Color("f06aa8"), Color("3aa050"), Color("e87820"), Color("8a8f9a")]
## Раздельный сбор: бумага, пластик, стекло, органика, остальное
const BINS := [
	{"label": "CARTA", "color": Color("2a6ad8")},
	{"label": "PLASTICA", "color": Color("f0c818")},
	{"label": "VETRO", "color": Color("2a9a4a")},
	{"label": "ORGANICO", "color": Color("7a4a26")},
	{"label": "RESIDUO", "color": Color("6a6e76")},
]
const BIN_SIZE := Vector3(0.6, 1.05, 0.64)
const LIE_TIME := 12.0            # сколько предмет лежит, прежде чем вернуться
const RETURN_DIST := 25.0         # ...и только когда игрок отъехал

enum { REST, FLYING, LYING }

var _kind: Array[String] = []
var _home: Array[Transform3D] = []
var _color: Array[Color] = []
var _owner: Array = []                    # Walker, за которым катится чемодан, или null
var _pos := PackedVector3Array()
var _rot := PackedVector3Array()          # углы Эйлера
var _vel := PackedVector3Array()
var _spin := PackedVector3Array()
var _state := PackedByteArray()
var _timer := PackedFloat32Array()
var _floor := PackedFloat32Array()        # высота земли под предметом
var _slot := PackedInt32Array()           # номер экземпляра в MultiMesh своего вида
var _mm := {}                             # вид -> MultiMesh
var _built := false
var _player: Scooter
var _tick := 0
static var _boxes := {}


func _enter_tree() -> void:
	instance = self


func _exit_tree() -> void:
	if instance == self:
		instance = null


## Поставить предмет. Возвращает его номер (для attach).
## floor_y — на какую высоту предмет падает (по умолчанию туда же, где стоит;
## для свечи на столе — на землю под столом).
func add(kind: String, pos: Vector3, yaw := 0.0, color := Color.WHITE, floor_y := NAN) -> int:
	_floor.append(pos.y if is_nan(floor_y) else floor_y)
	_kind.append(kind)
	_home.append(Transform3D(Basis(Vector3.UP, yaw), pos))
	_color.append(color)
	_owner.append(null)
	_pos.append(pos)
	_rot.append(Vector3(0, yaw, 0))
	_vel.append(Vector3.ZERO)
	_spin.append(Vector3.ZERO)
	_state.append(REST)
	_timer.append(0.0)
	_slot.append(-1)
	return _kind.size() - 1


func add_suitcase(pos: Vector3, yaw: float, rng: RandomNumberGenerator) -> int:
	return add("suitcase", pos, yaw, CASE_COLORS[rng.randi() % CASE_COLORS.size()])


## Чемодан на колёсиках катится за прохожим
func attach(id: int, walker: Node3D) -> void:
	_owner[id] = walker


## Площадка раздельного сбора: пять баков в ряд вдоль местной оси X, лицом в -Z
func add_bins(pos: Vector3, yaw: float) -> void:
	var holder := Node3D.new()
	holder.position = pos
	holder.rotation.y = yaw
	add_child(holder)
	var n := BINS.size()
	var row := BIN_SIZE.x * n + 0.04 * (n - 1)
	for i in n:
		var c: Color = BINS[i].color
		var x := -row * 0.5 + BIN_SIZE.x * 0.5 + i * (BIN_SIZE.x + 0.04)
		_part(holder, Vector3(BIN_SIZE.x, BIN_SIZE.y - 0.16, BIN_SIZE.z), Vector3(x, 0.1 + (BIN_SIZE.y - 0.16) * 0.5, 0), c.darkened(0.25))
		_part(holder, Vector3(BIN_SIZE.x + 0.04, 0.08, BIN_SIZE.z + 0.06), Vector3(x, BIN_SIZE.y - 0.02, -0.01), c)            # крышка
		_part(holder, Vector3(0.34, 0.2, 0.02), Vector3(x, 0.62, -BIN_SIZE.z * 0.5 - 0.01), Color("f4f4f0"))                  # наклейка
		_part(holder, Vector3(0.36, 0.05, 0.05), Vector3(x, BIN_SIZE.y - 0.12, -BIN_SIZE.z * 0.5 - 0.03), Color("202024"))     # ручка
		for wx in [-0.2, 0.2]:
			_part(holder, Vector3(0.06, 0.12, 0.12), Vector3(x + wx, 0.06, 0.2), Color("18181c"))                             # колёса
		var label := Label3D.new()
		label.text = BINS[i].label
		label.font_size = 24
		label.pixel_size = 0.0035
		label.modulate = Color("18181c")
		label.outline_size = 0
		label.position = Vector3(x, 0.62, -BIN_SIZE.z * 0.5 - 0.025)
		label.rotation.y = PI
		label.visibility_range_end = 14.0
		holder.add_child(label)
	NpcBake.flatten(holder)
	NpcBake.collapse(holder, false)
	# Один твёрдый блок на весь ряд: по крышкам можно ехать и скользить по кромке
	var body := StaticBody3D.new()
	body.position = Vector3(0, BIN_SIZE.y * 0.5 + 0.01, 0)
	var col := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(row, BIN_SIZE.y + 0.02, BIN_SIZE.z)
	col.shape = sh
	body.add_child(col)
	holder.add_child(body)
	# Рядом — пара мешков, которые не влезли
	var xf := holder.transform
	add("bag", xf * Vector3(row * 0.5 + 0.4, 0, 0.05), yaw + 0.6)
	add("bag", xf * Vector3(-row * 0.5 - 0.35, 0, -0.1), yaw - 0.4)


# ---------- Модели ----------

static func _box_mesh(size: Vector3) -> BoxMesh:
	var key := "%.3f|%.3f|%.3f" % [size.x, size.y, size.z]
	if not _boxes.has(key):
		var b := BoxMesh.new()
		b.size = size
		_boxes[key] = b
	return _boxes[key]


static func _part(parent: Node3D, size: Vector3, pos: Vector3, color: Color) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = _box_mesh(size)
	mi.set_meta("c", color)
	mi.position = pos
	parent.add_child(mi)


static func _b(size: Vector3, pos: Vector3, color: Color, rot := Vector3.ZERO) -> Array:
	return [_box_mesh(size), Transform3D(Basis.from_euler(rot), pos), color]


static func _cyl(r_bottom: float, r_top: float, h: float, pos: Vector3, color: Color) -> Array:
	var m := CylinderMesh.new()
	m.bottom_radius = r_bottom
	m.top_radius = r_top
	m.height = h
	m.radial_segments = 8
	m.rings = 1
	return [m, Transform3D(Basis.IDENTITY, pos), color]


static func _model(kind: String) -> ArrayMesh:
	var dark := Color("202024")
	match kind:
		"suitcase":
			# Корпус белый — его красит цвет экземпляра
			return NpcBake.merged([
				_b(Vector3(0.42, 0.6, 0.24), Vector3(0, 0.38, 0), Color.WHITE),
				_b(Vector3(0.43, 0.05, 0.25), Vector3(0, 0.5, 0), Color(0.72, 0.72, 0.72)),
				_b(Vector3(0.43, 0.05, 0.25), Vector3(0, 0.26, 0), Color(0.72, 0.72, 0.72)),
				_b(Vector3(0.03, 0.34, 0.03), Vector3(-0.12, 0.84, 0.09), Color(0.3, 0.3, 0.3)),
				_b(Vector3(0.03, 0.34, 0.03), Vector3(0.12, 0.84, 0.09), Color(0.3, 0.3, 0.3)),
				_b(Vector3(0.3, 0.04, 0.04), Vector3(0, 1.0, 0.09), Color(0.2, 0.2, 0.2)),
				_b(Vector3(0.07, 0.08, 0.08), Vector3(-0.16, 0.04, 0.08), Color(0.15, 0.15, 0.15)),
				_b(Vector3(0.07, 0.08, 0.08), Vector3(0.16, 0.04, 0.08), Color(0.15, 0.15, 0.15)),
			])
		"cone":
			return NpcBake.merged([
				_b(Vector3(0.38, 0.03, 0.38), Vector3(0, 0.015, 0), Color("e86a10")),
				_cyl(0.15, 0.03, 0.52, Vector3(0, 0.29, 0), Color("ff7a18")),
				_cyl(0.115, 0.085, 0.1, Vector3(0, 0.3, 0), Color("f8f8f8")),
			])
		"box":
			return NpcBake.merged([
				_b(Vector3(0.52, 0.4, 0.42), Vector3(0, 0.2, 0), Color("b88a52")),
				_b(Vector3(0.53, 0.05, 0.06), Vector3(0, 0.4, 0), Color("d8c8a0")),
				_b(Vector3(0.4, 0.3, 0.36), Vector3(0.03, 0.55, 0.01), Color("a87a44"), Vector3(0, 0.4, 0)),
			])
		"sign":
			return NpcBake.merged([
				_b(Vector3(0.52, 0.85, 0.03), Vector3(0, 0.42, -0.1), Color("1e3a2a"), Vector3(0.24, 0, 0)),
				_b(Vector3(0.52, 0.85, 0.03), Vector3(0, 0.42, 0.1), Color("1e3a2a"), Vector3(-0.24, 0, 0)),
				_b(Vector3(0.4, 0.07, 0.012), Vector3(0, 0.66, -0.175), Color("f4f0e0"), Vector3(0.24, 0, 0)),
				_b(Vector3(0.3, 0.05, 0.012), Vector3(0, 0.52, -0.14), Color("f0d040"), Vector3(0.24, 0, 0)),
				_b(Vector3(0.34, 0.05, 0.012), Vector3(0, 0.4, -0.11), Color("f4f0e0"), Vector3(0.24, 0, 0)),
			])
		"bin":
			return NpcBake.merged([
				_cyl(0.2, 0.24, 0.82, Vector3(0, 0.41, 0), Color("2a5a3a")),
				_cyl(0.26, 0.26, 0.05, Vector3(0, 0.84, 0), dark),
				_b(Vector3(0.2, 0.12, 0.02), Vector3(0, 0.55, -0.225), Color("f4f4f0")),
			])
		"candle":
			# Свеча в стакане; пламя (альфа 0) светится ночью, днём спрятано
			return NpcBake.merged([
				_cyl(0.06, 0.07, 0.1, Vector3(0, 0.05, 0), Color("d8e8f0")),
				_cyl(0.035, 0.035, 0.13, Vector3(0, 0.1, 0), Color("f4ecd8")),
				[Shapes.rounded(Vector3(0.06, 0.11, 0.06)), Transform3D(Basis.IDENTITY, Vector3(0, 0.23, 0)), Color(1.0, 0.72, 0.3, 0.0)],
			])
		"bag":
			return NpcBake.merged([
				[Shapes.rounded(Vector3(0.46, 0.4, 0.42)), Transform3D(Basis.IDENTITY, Vector3(0, 0.2, 0)), Color("1c1c20")],
				_b(Vector3(0.1, 0.12, 0.1), Vector3(0, 0.43, 0), Color("2a2a30")),
			])
		_:  # pot
			return NpcBake.merged([
				_cyl(0.15, 0.21, 0.32, Vector3(0, 0.16, 0), Color("b8603a")),
				[Shapes.rounded(Vector3(0.44, 0.36, 0.44)), Transform3D(Basis.IDENTITY, Vector3(0, 0.48, 0)), Color("3a8a3a")],
				_b(Vector3(0.09, 0.09, 0.09), Vector3(0.12, 0.62, 0.05), Color("f04a8a")),
				_b(Vector3(0.09, 0.09, 0.09), Vector3(-0.1, 0.6, -0.08), Color("f0d030")),
				_b(Vector3(0.09, 0.09, 0.09), Vector3(0.0, 0.66, 0.12), Color("f8f8f8")),
			])


func _build() -> void:
	_built = true
	var counts := {}
	for i in _kind.size():
		_slot[i] = counts.get(_kind[i], 0)
		counts[_kind[i]] = _slot[i] + 1
	for kind in counts:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = _model(kind)
		mm.instance_count = counts[kind]
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = Psx.glow_material(0.0, 3.0, true) if kind == "candle" else NpcBake.material()
		mmi.custom_aabb = AABB(Vector3(-400, -20, -400), Vector3(800, 80, 800))
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF      # мелочь: тени от неё дороже, чем заметны
		add_child(mmi)
		_mm[kind] = mm
	for i in _kind.size():
		(_mm[_kind[i]] as MultiMesh).set_instance_color(_slot[i], _color[i])
		_show(i)


func _show(i: int) -> void:
	(_mm[_kind[i]] as MultiMesh).set_instance_transform(_slot[i], Transform3D(Basis.from_euler(_rot[i]), _pos[i]))


# ---------- Жизнь ----------

func _physics_process(delta: float) -> void:
	if not _built:
		_build()
	if not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group("player") as Scooter
		if _player == null:
			return
	_tick += 1
	var pp := _player.global_position
	var can_kick := not _player.bailed and not _player.arrested and (absf(_player.speed) > 1.5 or _player.airborne or _player.grinding)
	for i in _kind.size():
		var st := _state[i]
		if st == REST:
			var own = _owner[i]
			if own != null:
				if not is_instance_valid(own):
					_owner[i] = null
				else:
					# Чемодан катится за хозяином; далеко от игрока — обновляем изредка
					var w := own as Node3D
					var op := w.global_position
					if not w.visible:
						# Хозяин ушёл домой — чемодан с ним
						if _pos[i].y > -100.0:
							_pos[i] = Vector3(op.x, -200.0, op.z)
							_show(i)
						continue
					if absf(op.x - pp.x) + absf(op.z - pp.z) < 70.0 or _tick % 12 == i % 12:
						var b := w.global_basis
						_pos[i] = op + b.z * 0.55 + b.x * 0.3
						_rot[i] = Vector3(-0.38, w.rotation.y, 0)
						_show(i)
			if not can_kick:
				continue
			var p := _pos[i]
			var dx := p.x - pp.x
			var dz := p.z - pp.z
			if absf(dx) > 1.0 or absf(dz) > 1.0:
				continue
			var k: Dictionary = KINDS[_kind[i]]
			if dx * dx + dz * dz < k.r * k.r and pp.y > p.y - 0.45 and pp.y < p.y + k.h:
				_kick(i, k)
		elif st == FLYING:
			var v := _vel[i]
			v.y -= 14.0 * delta
			var p := _pos[i] + v * delta
			_rot[i] += _spin[i] * delta
			var floor_y := _floor[i] + 0.12
			if p.y <= floor_y:
				p.y = floor_y
				if v.y < -3.0:
					v = Vector3(v.x * 0.5, -v.y * 0.3, v.z * 0.5)      # один отскок
					_spin[i] *= 0.5
				else:
					v = Vector3.ZERO
					_rot[i] = Vector3(PI * 0.5, _rot[i].y, 0)            # лежит на боку
					_state[i] = LYING
					_timer[i] = LIE_TIME
			_pos[i] = p
			_vel[i] = v
			_show(i)
		else:
			_timer[i] -= delta
			if _timer[i] <= 0.0:
				if _pos[i].distance_to(pp) > RETURN_DIST and _home[i].origin.distance_to(pp) > RETURN_DIST:
					# Вернули на место (или хозяин подобрал)
					_state[i] = REST
					_pos[i] = _home[i].origin
					_rot[i] = _home[i].basis.get_euler()
					_show(i)
				else:
					_timer[i] = 2.0


func _kick(i: int, k: Dictionary) -> void:
	_state[i] = FLYING
	var push := _player.velocity * 0.7
	push.y = 0.0
	if push.length() < 3.0:
		push = push.normalized() * 3.0 if push.length() > 0.1 else Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)) * 3.0
	_vel[i] = push + Vector3(randf_range(-2.0, 2.0), randf_range(3.5, 6.0), randf_range(-2.0, 2.0))
	_spin[i] = Vector3(randf_range(-8, 8), randf_range(-6, 6), randf_range(-8, 8))
	Game.combo_add(k.name, k.points)
	if k.crime:
		Game.npc_hit.emit("prop")
	var own = _owner[i]
	if own != null and is_instance_valid(own) and own.has_method("lost_stuff"):
		own.lost_stuff()
