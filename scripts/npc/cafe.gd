class_name Cafe
extends Node3D
## Терраса уличного кафе: столики под зонтами, туристы с едой, официанты.
## Столик — твёрдый, на него можно запрыгнуть. Пролетел над столом —
## еда разлетается, гости вскакивают, комбо растёт, полиция начинает погоню.
## Через RESET секунд (и когда игрок отъехал) официанты накрывают заново.

const TABLE_H := 0.75
const TABLE_R := 0.5
const RESET := 30.0
const LIGHTS_SPAN := 5.2               # гирлянда тянется между зонтами не дальше этого
const LIGHTS_SEG := 8                   # отрезков провода на пролёт (лампочек на одну меньше)
const DISHES := ["Пицца в полёте", "Паста всмятку", "Спритц на вынос", "Джелато по асфальту", "Канноли врассыпную"]
const SHOUTS := ["MAMMA MIA!", "МОЯ ПАСТА!", "EHI!", "BASTA!", "ПОЛИЦИЯ!"]

var table_spots: Array[Vector3] = []
var seat_axis := Vector3(0, 0, 1)      # вдоль какой оси стоят стулья у стола
var seed_value := 7
var night_share := 0.45                # доля гостей, которые приходят только вечером
var night_guests: Array[Sitter] = []

var _rng := RandomNumberGenerator.new()
var _tables := []                      # {pos, food: Node3D, guests: [Sitter], smashed: float}
var _debris := []                      # {node, vel, spin, life}
var _player: Scooter
var _chunk_meshes: Array[Mesh] = []
var _cone: CylinderMesh


func _ready() -> void:
	_rng.seed = seed_value
	for size in [Vector3(0.26, 0.03, 0.26), Vector3(0.12, 0.1, 0.12), Vector3(0.07, 0.14, 0.07), Vector3(0.16, 0.05, 0.1)]:
		_chunk_meshes.append(Shapes.rounded(size))
	for p in table_spots:
		_build_table(p)
	_string_lights()


## Гирлянды: от мачты к мачте соседних зонтов, с провисом. Провода — один меш,
## лампочки — один MultiMesh; ночью горят.
func _string_lights() -> void:
	if table_spots.size() < 2:
		return
	var holder := Node3D.new()
	add_child(holder)
	var off: Vector3 = seat_axis.cross(Vector3.UP) * 0.62
	var tops: Array[Vector3] = []
	for p in table_spots:
		tops.append(p + off + Vector3(0, 3.1, 0))
		NpcModels._cyl(holder, 0.02, 0.5, p + off + Vector3(0, 2.86, 0), Color("d0d0d0"))      # мачта над зонтом
	var bulbs: Array[Vector3] = []
	var wire_color := Color("1c1c20")
	for i in tops.size():
		for j in range(i + 1, tops.size()):
			var a := tops[i]
			var b := tops[j]
			if a.distance_to(b) > LIGHTS_SPAN:
				continue
			var prev := a
			for k in range(1, LIGHTS_SEG + 1):
				var t := float(k) / LIGHTS_SEG
				var pt := a.lerp(b, t) - Vector3(0, 4.0 * 0.42 * t * (1.0 - t), 0)      # провис
				var d := pt - prev
				var wire := MeshInstance3D.new()
				wire.mesh = Props._box_mesh(Vector3(0.014, 0.014, snappedf(d.length(), 0.01)))
				wire.set_meta("c", wire_color)
				wire.transform = Transform3D(Basis.looking_at(d.normalized(), Vector3.UP), (prev + pt) * 0.5)
				holder.add_child(wire)
				if k < LIGHTS_SEG:
					bulbs.append(pt - Vector3(0, 0.06, 0))
				prev = pt
	NpcBake.flatten(holder)
	NpcBake.collapse(holder, false)
	if bulbs.is_empty():
		return
	var ball := SphereMesh.new()
	ball.radius = 0.06
	ball.height = 0.12
	ball.radial_segments = 6
	ball.rings = 3
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = NpcBake.merged([[ball, Transform3D.IDENTITY, Color(1, 1, 1, 0)]])       # альфа 0 — светится
	mm.instance_count = bulbs.size()
	var palette := [Color("ffd890"), Color("ffe6b8"), Color("ffc060"), Color("ffd890"), Color("ff6a6a"), Color("6ad0ff"), Color("8aff8a")]
	for i in bulbs.size():
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, bulbs[i]))
		mm.set_instance_color(i, palette[_rng.randi() % palette.size()])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = Psx.glow_material(0.3, 3.2)
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = 110.0
	add_child(mmi)


func _build_table(p: Vector3) -> void:
	# Столик — твёрдый цилиндр
	var body := StaticBody3D.new()
	body.position = p + Vector3(0, TABLE_H * 0.5, 0)
	var col := CollisionShape3D.new()
	var sh := CylinderShape3D.new()
	sh.radius = TABLE_R
	sh.height = TABLE_H
	col.shape = sh
	body.add_child(col)
	add_child(body)

	# Всё видимое: столешница, нога, стулья, зонт — один меш
	var look := Node3D.new()
	look.position = p
	add_child(look)
	var white := Color("eee8dc")
	NpcModels._cyl(look, TABLE_R, 0.05, Vector3(0, TABLE_H - 0.025, 0), white)
	NpcModels._cyl(look, 0.05, TABLE_H - 0.05, Vector3(0, (TABLE_H - 0.05) * 0.5, 0), Color("404048"))
	NpcModels._cyl(look, 0.26, 0.03, Vector3(0, 0.015, 0), Color("404048"))
	var canopy: Color = [Color("f0e6c8"), Color("d8483a"), Color("3a8a6a"), Color("f0b830")][_rng.randi() % 4]
	NpcModels._cyl(look, 0.03, 2.5, Vector3(0.0, 1.25, 0.0) + seat_axis.cross(Vector3.UP) * 0.62, Color("d0d0d0"))
	var top := MeshInstance3D.new()
	if _cone == null:
		_cone = CylinderMesh.new()
		_cone.top_radius = 0.08
		_cone.bottom_radius = 1.5
		_cone.height = 0.45
		_cone.radial_segments = 8
		_cone.rings = 1
	top.mesh = _cone
	top.set_meta("c", canopy)
	top.position = Vector3(0, 2.6, 0) + seat_axis.cross(Vector3.UP) * 0.62
	look.add_child(top)

	var guests: Array[Sitter] = []
	for s in [-1.0, 1.0]:
		var seat: Vector3 = seat_axis * s * 0.85
		NpcModels._box(look, Vector3(0.42, 0.06, 0.42), seat + Vector3(0, 0.45, 0), Color("c8402a"))       # сиденье
		NpcModels._box(look, Vector3(0.42, 0.5, 0.05), seat + seat_axis * s * 0.2 + Vector3(0, 0.72, 0), Color("c8402a"))
		NpcModels._cyl(look, 0.03, 0.44, seat + Vector3(0, 0.22, 0), Color("404048"))
		if _rng.randf() < 0.85:
			var what: String = ["eat", "eat", "photo", "photo", "talk", "phone"][_rng.randi() % 6]
			var g := Sitter.create(p + seat, -seat_axis * s, what, _rng.randi(), true, 0.48)
			add_child(g)
			guests.append(g)
			if _rng.randf() < night_share:
				night_guests.append(g)
			if Props.instance and _rng.randf() < 0.4:
				# Турист с чемоданом: стоит сбоку от стула
				var side: Vector3 = seat_axis.cross(Vector3.UP) * (0.6 if _rng.randf() < 0.5 else -0.6)
				Props.instance.add_suitcase(p + seat * 1.15 + side, _rng.randf() * TAU, _rng)
	NpcBake.flatten(look)

	if Props.instance:
		# Свеча посреди стола; собьёшь — улетит на землю
		Props.instance.add("candle", p + Vector3(0, TABLE_H, 0), 0.0, Color.WHITE, p.y)
	var t := {"pos": p, "guests": guests, "smashed": 0.0, "food": null}
	_tables.append(t)
	_lay_table(t)


## Еда на столе: тарелки, пицца, паста, бокалы — один меш, пока цела
func _lay_table(t: Dictionary) -> void:
	var food := Node3D.new()
	food.position = (t.pos as Vector3) + Vector3(0, TABLE_H, 0)
	add_child(food)
	for s in [-1.0, 1.0]:
		var at: Vector3 = seat_axis * s * 0.24
		NpcModels._cyl(food, 0.15, 0.015, at + Vector3(0, 0.008, 0), Color("fafafa"))                  # тарелка
		match _rng.randi() % 4:
			0:
				NpcModels._cyl(food, 0.13, 0.02, at + Vector3(0, 0.025, 0), Color("e8b860"))            # пицца
				NpcModels._cyl(food, 0.1, 0.022, at + Vector3(0, 0.027, 0), Color("d83a28"))
			1: NpcModels._box(food, Vector3(0.18, 0.09, 0.18), at + Vector3(0, 0.05, 0), Color("f0d070"))  # паста
			2:
				NpcModels._box(food, Vector3(0.1, 0.1, 0.1), at + Vector3(0, 0.06, 0), Color("f8f0e0"))    # джелато
				NpcModels._box(food, Vector3(0.09, 0.09, 0.09), at + Vector3(0.02, 0.13, 0), Color("f08ab0"))
			_: NpcModels._box(food, Vector3(0.2, 0.06, 0.12), at + Vector3(0, 0.04, 0), Color("c89050"))   # канноли
		var side: Vector3 = seat_axis.cross(Vector3.UP) * 0.2
		NpcModels._box(food, Vector3(0.07, 0.15, 0.07), at * 0.3 + side * s + Vector3(0, 0.075, 0), Color("ff8a30"))  # спритц
	NpcBake.flatten(food)
	t.food = food


func _physics_process(delta: float) -> void:
	if not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group("player") as Scooter
		if _player == null:
			return
	var pp := _player.global_position
	for t in _tables:
		var tp: Vector3 = t.pos
		var d := Vector2(pp.x - tp.x, pp.z - tp.z).length()
		if t.smashed > 0.0:
			t.smashed -= delta
			if t.smashed <= 0.0:
				if d > 18.0:
					_lay_table(t)
				else:
					t.smashed = 3.0               # при игроке заново не накрываем
		elif d < TABLE_R + 0.45 and pp.y > tp.y + 0.3 and pp.y < tp.y + 1.9 and not _player.bailed:
			_smash(t)
	# Разлетевшаяся еда: баллистика, потом лежит и исчезает
	var i := _debris.size() - 1
	while i >= 0:
		var c: Dictionary = _debris[i]
		var n: Node3D = c.node
		c.life -= delta
		if n.position.y > 0.04 or c.vel.y > 0.0:
			c.vel.y -= 14.0 * delta
			n.position += c.vel * delta
			n.rotation += c.spin * delta
			if n.position.y <= 0.04:
				n.position.y = 0.04
				c.vel = Vector3.ZERO
		if c.life <= 0.0:
			n.queue_free()
			_debris.remove_at(i)
		i -= 1


func _smash(t: Dictionary) -> void:
	t.smashed = RESET
	var food: Node3D = t.food
	var origin := food.global_position
	food.queue_free()
	t.food = null
	var push := _player.velocity * 0.45
	push.y = 0.0
	for k in 10:
		var mi := MeshInstance3D.new()
		mi.mesh = _chunk_meshes[k % _chunk_meshes.size()]
		var c: Color = [Color("fafafa"), Color("e8b860"), Color("ff8a30"), Color("d83a28"), Color("f0d070")][k % 5]
		mi.material_override = Psx.color(c)
		add_child(mi)
		mi.global_position = origin + Vector3(randf_range(-0.3, 0.3), 0.05, randf_range(-0.3, 0.3))
		_debris.append({
			"node": mi,
			"vel": push + Vector3(randf_range(-2.5, 2.5), randf_range(3.0, 6.5), randf_range(-2.5, 2.5)),
			"spin": Vector3(randf_range(-9, 9), randf_range(-9, 9), randf_range(-9, 9)),
			"life": randf_range(6.0, 10.0),
		})
	for g in t.guests:
		(g as Sitter).scare(4.0)
	Game.combo_add(DISHES[randi() % DISHES.size()], 300)
	Game.trick_popup.emit(SHOUTS[randi() % SHOUTS.size()])
	Game.npc_hit.emit("cafe")            # тряска камеры и повод для полиции
