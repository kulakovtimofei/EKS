class_name FishMarket
extends Node3D
## Рыбный рынок: прилавки со льдом и рыбой под тентами, торговцы, покупатели.
## Тент — твёрдая крыша: на неё можно запрыгнуть с ящика у прилавка,
## ехать по ней, скользить по кромке и перепрыгивать с крыши на крышу.
## Проехал или пролетел по прилавку — рыба разлетается.
## Вся рыба рынка рисуется одним вызовом (MultiMesh).
## Ночью рынок закрыт: торговцы и покупатели расходятся, рыбу убирают,
## прилавки накрыты брезентом. Утром всё возвращается. Крыши остаются.

const COUNTER := Vector3(4.5, 0.9, 1.8)
const ROOF := Vector3(5.0, 0.12, 3.0)
const ROOF_Y := 2.6
const ROOF_TILT := 0.1
const CRATE := Vector3(1.0, 1.2, 1.0)          # ступенька на крышу
const FISH_PER_STALL := 30
const RESET := 25.0
const FISH_COLORS := [Color("b8c4d0"), Color("8a9ab0"), Color("d8dde4"), Color("e88a7a"), Color("f0a050"), Color("4a5a70"), Color("c05a8a")]
const SHOUTS := ["МОЯ РЫБА!", "PESCE FRESCO!", "АЙ, ТУНЕЦ!", "MANNAGGIA!"]

var stalls: Array[Vector3] = []
var seed_value := 77

var _rng := RandomNumberGenerator.new()
var _fish_mesh: ArrayMesh
var _state := []                        # по прилавку: {pos, cool, vendor}
var _debris := []
var _player: Scooter
var _people: Array[Sitter] = []
var _fish: MultiMeshInstance3D
var _covers: MultiMeshInstance3D
var _clock: DayNight
var _center := Vector3.ZERO
var open := true


func _ready() -> void:
	_rng.seed = seed_value
	# Рыбина вдоль оси Z: тушка и хвост
	_fish_mesh = NpcBake.merged([
		[Shapes.rounded(Vector3(0.15, 0.1, 0.5)), Transform3D.IDENTITY, Color.WHITE],
		[Shapes.rounded(Vector3(0.03, 0.17, 0.13)), Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.28)), Color(0.8, 0.8, 0.8)],
	])
	var wood := Psx.mat("wood", Color("c0a080"), 0.8)
	var crate_wood := Psx.mat("wood", Color("9a7a54"), 1.2)
	var ice := Psx.color(Color("dceaf0"), 0.2)
	var awning := Psx.mat("awning", Color.WHITE, 1.0, true)
	var fish_xf: Array[Transform3D] = []
	var fish_col: Array[Color] = []

	for p in stalls:
		Build.box(self, COUNTER, p + Vector3(0, COUNTER.y * 0.5, 0), wood, true)
		Build.box(self, Vector3(4.3, 0.12, 1.6), p + Vector3(0, 0.96, 0), ice, false)
		for px in [-2.3, 2.3]:
			for pz in [-1.7, 1.1]:
				Build.box(self, Vector3(0.08, ROOF_Y, 0.08), p + Vector3(px, ROOF_Y * 0.5, pz), wood, false)
		var roof := Build.box(self, ROOF, p + Vector3(0, ROOF_Y, -0.3), awning, true)
		roof.rotation.x = ROOF_TILT
		Build.box(self, CRATE, p + Vector3(2.9, CRATE.y * 0.5, 0.2), crate_wood, true)
		Build.box(self, Vector3(0.9, 0.5, 0.7), p + Vector3(-2.75, 0.25, 0.9), crate_wood, false)   # ящик с уловом
		# Рыба на льду
		for k in FISH_PER_STALL:
			var s := _rng.randf_range(0.55, 1.5)
			var at := p + Vector3(_rng.randf_range(-1.95, 1.95), 1.06 + _rng.randf() * 0.03, _rng.randf_range(-0.62, 0.62))
			fish_xf.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s, s)), at))
			fish_col.append(FISH_COLORS[_rng.randi() % FISH_COLORS.size()])
		# ...в ящике и на крюках под тентом
		for k in 5:
			fish_xf.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU), p + Vector3(-2.75 + _rng.randf_range(-0.3, 0.3), 0.54, 0.9 + _rng.randf_range(-0.2, 0.2))))
			fish_col.append(FISH_COLORS[_rng.randi() % 3])
		for k in 4:
			var hang := Basis(Vector3.RIGHT, PI * 0.5).scaled(Vector3(1.3, 1.3, 1.3))
			fish_xf.append(Transform3D(hang, p + Vector3(-1.5 + k * 1.0, 2.05, -1.55)))
			fish_col.append(FISH_COLORS[_rng.randi() % FISH_COLORS.size()])

		# Торговец за прилавком, покупатели перед ним
		var vendor := Sitter.create(p + Vector3(_rng.randf_range(-1.2, 1.2), 0, -1.6), Vector3(0, 0, 1), "talk", _rng.randi(), false)
		vendor.variant = "vendor"
		add_child(vendor)
		_people.append(vendor)
		for k in _rng.randi_range(1, 2):
			var buyer := Sitter.create(p + Vector3(_rng.randf_range(-1.8, 1.8), 0, _rng.randf_range(1.7, 2.2)), Vector3(0, 0, -1),
				["talk", "talk", "film", "phone", "listen"][_rng.randi() % 5], _rng.randi(), false)
			add_child(buyer)
			_people.append(buyer)
		_state.append({"pos": p, "cool": 0.0, "vendor": vendor})

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _fish_mesh
	mm.instance_count = fish_xf.size()
	for i in fish_xf.size():
		mm.set_instance_transform(i, fish_xf[i])
		mm.set_instance_color(i, fish_col[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = NpcBake.material()
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	_fish = mmi

	# Брезент на прилавках — виден, только когда рынок закрыт
	var tarp := MultiMesh.new()
	tarp.transform_format = MultiMesh.TRANSFORM_3D
	tarp.mesh = NpcBake.merged([
		[Props._box_mesh(Vector3(4.5, 0.22, 1.8)), Transform3D(Basis.IDENTITY, Vector3(0, 1.1, 0)), Color("4a6a8a")],
		[Props._box_mesh(Vector3(4.56, 0.5, 0.04)), Transform3D(Basis.IDENTITY, Vector3(0, 0.9, 0.92)), Color("3e5a78")],
		[Props._box_mesh(Vector3(4.56, 0.5, 0.04)), Transform3D(Basis.IDENTITY, Vector3(0, 0.9, -0.92)), Color("3e5a78")],
	])
	tarp.instance_count = stalls.size()
	for i in stalls.size():
		tarp.set_instance_transform(i, Transform3D(Basis.IDENTITY, stalls[i]))
		_center += stalls[i] / stalls.size()
	_covers = MultiMeshInstance3D.new()
	_covers.multimesh = tarp
	_covers.material_override = NpcBake.material()
	_covers.visible = false
	add_child(_covers)
	_clock = get_parent().get_node_or_null("DayNight") as DayNight
	if _clock and _clock.is_night():
		_set_open(false)                 # заезд начался ночью — рынок уже закрыт


func _set_open(on: bool) -> void:
	open = on
	_fish.visible = on
	_covers.visible = not on
	for s in _people:
		s.set_active(on)


func _physics_process(delta: float) -> void:
	if not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group("player") as Scooter
		if _player == null:
			return
	var pp := _player.global_position
	# Открываемся утром и закрываемся вечером, когда игрок не рядом
	if _clock and open == _clock.is_night() and Vector2(pp.x - _center.x, pp.z - _center.z).length() > 42.0:
		_set_open(not _clock.is_night())
	for st in _state:
		if not open:
			break
		st.cool = maxf(0.0, st.cool - delta)
		var p: Vector3 = st.pos
		# Самокат на прилавке или пролетает прямо над ним
		if st.cool <= 0.0 and absf(pp.x - p.x) < COUNTER.x * 0.5 and absf(pp.z - p.z) < COUNTER.z * 0.5 \
				and pp.y > COUNTER.y - 0.2 and pp.y < ROOF_Y - 0.6 and not _player.bailed:
			_scatter(st)
	var i := _debris.size() - 1
	while i >= 0:
		var c: Dictionary = _debris[i]
		var n: Node3D = c.node
		c.life -= delta
		if n.position.y > 0.06 or c.vel.y > 0.0:
			c.vel.y -= 14.0 * delta
			n.position += c.vel * delta
			n.rotation += c.spin * delta
			if n.position.y <= 0.06:
				n.position.y = 0.06
				n.rotation.x = 0.0
				n.rotation.z = 0.0
				c.vel = Vector3.ZERO
		if c.life <= 0.0:
			n.queue_free()
			_debris.remove_at(i)
		i -= 1


func _scatter(st: Dictionary) -> void:
	st.cool = RESET
	var push := _player.velocity * 0.4
	push.y = 0.0
	for k in 12:
		var mi := MeshInstance3D.new()
		mi.mesh = _fish_mesh
		mi.material_override = Psx.color(FISH_COLORS[k % FISH_COLORS.size()])
		add_child(mi)
		mi.global_position = _player.global_position + Vector3(randf_range(-0.8, 0.8), 0.2, randf_range(-0.5, 0.5))
		_debris.append({
			"node": mi,
			"vel": push + Vector3(randf_range(-2.5, 2.5), randf_range(3.5, 7.0), randf_range(-2.5, 2.5)),
			"spin": Vector3(randf_range(-9, 9), randf_range(-9, 9), randf_range(-9, 9)),
			"life": randf_range(6.0, 10.0),
		})
	(st.vendor as Sitter).scare(4.0)
	Game.combo_add("Рыбный дождь", 250)
	Game.trick_popup.emit(SHOUTS[randi() % SHOUTS.size()])
	Game.npc_hit.emit("market")
