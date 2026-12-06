class_name NpcModels
extends RefCounted
## Низкополигональные NPC: прохожие, курьеры «Хвать», конная полиция,
## машины. Возвращают словарь с узлами для анимации.

const SKINS := [Color("f0c8a0"), Color("e0a07a"), Color("b47850"), Color("7a4a2c"), Color("ffd8b8")]
const HAIR := [Color("1a1410"), Color("4a2a14"), Color("c89a50"), Color("8a8a8a"), Color("a03018")]
const TOPS := [Color("c83c3c"), Color("3c6ec8"), Color("e8e0d0"), Color("3c8c4a"), Color("8a4ab4"), Color("e8a030"), Color("2a2a30"), Color("e86aa0")]
const BOTTOMS := [Color("27305a"), Color("3a3a40"), Color("6a5a40"), Color("1a1a1e"), Color("4a6a8a")]

# Фирменные цвета вымышленной службы доставки «Хвать»
const KHVAT_ORANGE := Color("ff6a1a")
const KHVAT_PURPLE := Color("5a2a9a")

static var _cyl_cache := {}


static func human(root: Node3D, rng: RandomNumberGenerator, top := Color(0, 0, 0, 0), bottom := Color(0, 0, 0, 0)) -> Dictionary:
	var skin: Color = SKINS[rng.randi() % SKINS.size()]
	if top.a == 0.0:
		top = TOPS[rng.randi() % TOPS.size()]
	if bottom.a == 0.0:
		bottom = BOTTOMS[rng.randi() % BOTTOMS.size()]
	var tall := rng.randf_range(0.9, 1.1)
	var body := Node3D.new()
	body.scale = Vector3(rng.randf_range(0.9, 1.15), tall, rng.randf_range(0.9, 1.1))
	root.add_child(body)

	var legs: Array[Node3D] = []
	for i in 2:
		var hip := Node3D.new()
		hip.position = Vector3(-0.1 if i == 0 else 0.1, 0.85, 0)
		body.add_child(hip)
		_box(hip, Vector3(0.15, 0.8, 0.16), Vector3(0, -0.4, 0), bottom)
		_box(hip, Vector3(0.15, 0.08, 0.26), Vector3(0, -0.82, -0.05), Color("2a2a2a"))
		legs.append(hip)
	_box(body, Vector3(0.42, 0.6, 0.24), Vector3(0, 1.15, 0), top)
	var arms: Array[Node3D] = []
	for i in 2:
		var sh := Node3D.new()
		sh.position = Vector3(-0.27 if i == 0 else 0.27, 1.4, 0)
		body.add_child(sh)
		_box(sh, Vector3(0.12, 0.55, 0.13), Vector3(0, -0.27, 0), top)
		_box(sh, Vector3(0.1, 0.1, 0.1), Vector3(0, -0.58, 0), skin)
		arms.append(sh)
	_box(body, Vector3(0.24, 0.26, 0.24), Vector3(0, 1.6, 0), skin)
	var hair_c: Color = HAIR[rng.randi() % HAIR.size()]
	_box(body, Vector3(0.26, 0.09, 0.26), Vector3(0, 1.75, 0.01), hair_c)
	if rng.randf() < 0.4:
		_box(body, Vector3(0.26, 0.2, 0.06), Vector3(0, 1.62, 0.13), hair_c)   # длинные волосы
	return {"body": body, "legs": legs, "arms": arms}


static func courier(root: Node3D, rng: RandomNumberGenerator) -> Dictionary:
	## Курьер «Хвать» на велике с большим коробом
	var bike := Node3D.new()
	root.add_child(bike)
	_cyl(bike, 0.33, 0.05, Vector3(0, 0.33, -0.55), Color("1a1a1a"), Vector3(0, 0, PI * 0.5))
	_cyl(bike, 0.33, 0.05, Vector3(0, 0.33, 0.55), Color("1a1a1a"), Vector3(0, 0, PI * 0.5))
	_box(bike, Vector3(0.05, 0.05, 1.0), Vector3(0, 0.6, 0), KHVAT_PURPLE, Vector3(0.15, 0, 0))
	_box(bike, Vector3(0.05, 0.5, 0.05), Vector3(0, 0.6, -0.5), Color("c0c0c0"), Vector3(0.3, 0, 0))
	_box(bike, Vector3(0.5, 0.04, 0.04), Vector3(0, 0.95, -0.55), Color("1a1a1a"))
	_box(bike, Vector3(0.18, 0.05, 0.25), Vector3(0, 0.85, 0.25), Color("1a1a1a"))

	var r := human(bike, rng, KHVAT_ORANGE, Color("2a2a30"))
	var body: Node3D = r.body
	body.position = Vector3(0, -0.05, 0.25)
	body.rotation.x = -0.35
	for a in r.arms:
		(a as Node3D).rotation.x = 1.1
	# Шлем
	_box(body, Vector3(0.28, 0.12, 0.3), Vector3(0, 1.79, 0), KHVAT_ORANGE)
	# Короб с логотипом
	_box(body, Vector3(0.5, 0.5, 0.42), Vector3(0, 1.3, 0.38), KHVAT_ORANGE)
	_box(body, Vector3(0.52, 0.12, 0.44), Vector3(0, 1.3, 0.38), KHVAT_PURPLE)
	var logo := Label3D.new()
	logo.text = "ХВАТЬ"
	logo.font_size = 48
	logo.pixel_size = 0.004
	logo.outline_size = 0
	logo.modulate = Color.WHITE
	logo.position = Vector3(0, 1.46, 0.595)
	logo.rotation.y = 0.0
	body.add_child(logo)
	return {"body": bike, "legs": r.legs, "arms": r.arms}


static func police_horse(root: Node3D, rng: RandomNumberGenerator) -> Dictionary:
	var horse := Node3D.new()
	root.add_child(horse)
	var coat: Color = [Color("5a3a22"), Color("2a1e16"), Color("8a6a4a"), Color("d8d0c0")][rng.randi() % 4]
	_box(horse, Vector3(0.6, 0.7, 1.7), Vector3(0, 1.45, 0), coat)                  # корпус
	var neck := Node3D.new()
	neck.position = Vector3(0, 1.7, -0.75)
	neck.rotation.x = -0.6
	horse.add_child(neck)
	_box(neck, Vector3(0.32, 0.9, 0.4), Vector3(0, 0.4, 0), coat)
	_box(neck, Vector3(0.3, 0.32, 0.7), Vector3(0, 0.85, -0.2), coat, Vector3(0.6, 0, 0))   # голова
	_box(neck, Vector3(0.06, 0.6, 0.12), Vector3(0, 0.45, 0.2), Color("1a1410"))    # грива
	_box(horse, Vector3(0.12, 0.7, 0.12), Vector3(0, 1.3, 0.9), Color("1a1410"), Vector3(0.4, 0, 0))  # хвост
	_box(horse, Vector3(0.64, 0.12, 0.6), Vector3(0, 1.82, 0.05), Color("2a2a5a"))  # чепрак
	var legs: Array[Node3D] = []
	for p in [Vector3(-0.2, 1.15, -0.65), Vector3(0.2, 1.15, -0.65), Vector3(-0.2, 1.15, 0.65), Vector3(0.2, 1.15, 0.65)]:
		var hip := Node3D.new()
		hip.position = p
		horse.add_child(hip)
		_box(hip, Vector3(0.14, 1.1, 0.16), Vector3(0, -0.55, 0), coat)
		_box(hip, Vector3(0.16, 0.12, 0.18), Vector3(0, -1.1, 0), Color("1a1410"))
		legs.append(hip)
	# Всадник: светоотражающая куртка, фуражка
	var r := human(horse, rng, Color("e8f020"), Color("1a1a2a"))
	var body: Node3D = r.body
	body.position = Vector3(0, 1.05, 0.05)
	(r.legs[0] as Node3D).rotation.z = -0.5
	(r.legs[1] as Node3D).rotation.z = 0.5
	_box(body, Vector3(0.43, 0.08, 0.25), Vector3(0, 1.2, 0), Color("c0c0c0"))       # полоса
	_box(body, Vector3(0.3, 0.1, 0.32), Vector3(0, 1.8, -0.02), Color("101830"))     # фуражка
	_box(body, Vector3(0.3, 0.03, 0.14), Vector3(0, 1.75, -0.2), Color("101010"))    # козырёк
	return {"body": horse, "legs": legs, "neck": neck}


static func car(root: Node3D, rng: RandomNumberGenerator) -> Dictionary:
	var paint: Color = [Color("c8202a"), Color("2a5ac8"), Color("e8e0c8"), Color("3a8a4a"), Color("e8b020"), Color("4a4a50")][rng.randi() % 6]
	var car_node := Node3D.new()
	root.add_child(car_node)
	_box(car_node, Vector3(1.8, 0.6, 4.2), Vector3(0, 0.6, 0), paint)
	_box(car_node, Vector3(1.6, 0.55, 2.2), Vector3(0, 1.15, 0.25), paint.darkened(0.1))
	_box(car_node, Vector3(1.62, 0.4, 2.0), Vector3(0, 1.15, 0.25), Color("203040"))  # стёкла
	_box(car_node, Vector3(1.82, 0.12, 0.1), Vector3(0, 0.45, -2.11), Color("c0c0c0"))
	_box(car_node, Vector3(1.82, 0.12, 0.1), Vector3(0, 0.45, 2.11), Color("c0c0c0"))
	for x in [-0.6, 0.6]:
		_box(car_node, Vector3(0.35, 0.15, 0.05), Vector3(x, 0.7, -2.11), Color("fff8c0"), Vector3.ZERO, 2.0)
		_box(car_node, Vector3(0.3, 0.12, 0.05), Vector3(x, 0.7, 2.11), Color("ff2020"), Vector3.ZERO, 1.5)
	for p in [Vector3(-0.85, 0.32, -1.3), Vector3(0.85, 0.32, -1.3), Vector3(-0.85, 0.32, 1.3), Vector3(0.85, 0.32, 1.3)]:
		_cyl(car_node, 0.32, 0.22, p, Color("141414"), Vector3(0, 0, PI * 0.5))
	return {"body": car_node}


# ---------- Типажи толпы ----------

## Турист: панама или кепка, фотоаппарат на груди или рюкзак, телефон в руке
static func tourist(root: Node3D, rng: RandomNumberGenerator) -> Dictionary:
	var top: Color = [Color("f0e8d8"), Color("e86aa0"), Color("58b8d8"), Color("f0c040"), Color("e85030"), Color("7ac870")][rng.randi() % 6]
	var bottom: Color = [Color("c8b890"), Color("e8e0d0"), Color("5a7a9a"), Color("3a3a40")][rng.randi() % 4]
	var r := human(root, rng, top, bottom)
	var body: Node3D = r.body
	if rng.randf() < 0.6:
		_box(body, Vector3(0.42, 0.04, 0.42), Vector3(0, 1.8, 0), Color("e8dcb0"))            # панама: поля
		_box(body, Vector3(0.26, 0.1, 0.26), Vector3(0, 1.85, 0), Color("e8dcb0"))
	else:
		_box(body, Vector3(0.27, 0.09, 0.28), Vector3(0, 1.8, 0), top.darkened(0.3))          # кепка
		_box(body, Vector3(0.22, 0.03, 0.14), Vector3(0, 1.77, -0.19), top.darkened(0.3))
	if rng.randf() < 0.55:
		_box(body, Vector3(0.15, 0.1, 0.09), Vector3(0, 1.18, -0.17), Color("202024"))        # фотоаппарат
		_box(body, Vector3(0.07, 0.07, 0.06), Vector3(0, 1.18, -0.23), Color("404048"))
	else:
		_box(body, Vector3(0.3, 0.4, 0.15), Vector3(0, 1.2, 0.2), top.darkened(0.25))         # рюкзак
	_box(r.arms[1], Vector3(0.07, 0.13, 0.03), Vector3(0, -0.66, -0.03), Color("18181c"))   # телефон
	return r


## Экскурсовод: высоко держит флажок, за ним идёт группа
static func guide(root: Node3D, rng: RandomNumberGenerator) -> Dictionary:
	var r := human(root, rng, Color("e83a3a"), Color("e8e0d0"))
	var arm: Node3D = r.arms[1]
	_box(arm, Vector3(0.03, 1.1, 0.03), Vector3(0, -1.1, 0), Color("d8d8d8"))                 # древко
	_box(arm, Vector3(0.34, 0.22, 0.02), Vector3(0.17, -1.52, 0), Color("ffd020"))            # флажок
	r["arm_fixed"] = [NAN, 2.95]
	return r


## Официант: белая рубашка, фартук, поднос с бокалами
static func waiter(root: Node3D, rng: RandomNumberGenerator) -> Dictionary:
	var r := human(root, rng, Color("f4f4f0"), Color("18181c"))
	var body: Node3D = r.body
	_box(body, Vector3(0.44, 0.42, 0.05), Vector3(0, 0.9, -0.12), Color("18181c"))            # фартук
	_box(body, Vector3(0.1, 0.05, 0.04), Vector3(0, 1.42, -0.12), Color("18181c"))            # бабочка
	var tray := Node3D.new()
	tray.position = Vector3(0, -0.62, 0)
	tray.rotation.x = -1.35                      # рука поднята вперёд — поднос остаётся ровным
	(r.arms[0] as Node3D).add_child(tray)
	_cyl(tray, 0.22, 0.02, Vector3(0, 0.02, -0.05), Color("c8ccd4"))
	for p in [Vector3(-0.08, 0.1, -0.1), Vector3(0.09, 0.1, -0.02), Vector3(0, 0.1, 0.06)]:
		_box(tray, Vector3(0.06, 0.14, 0.06), p, Color("ff8a30"))                               # спритц
	r["arm_fixed"] = [1.35, NAN]
	return r


## Собака на поводке. Возвращает корень, ноги (4), хвост и голову для анимации.
static func dog(root: Node3D, rng: RandomNumberGenerator) -> Dictionary:
	var coat: Color = [Color("8a5a30"), Color("f0ece0"), Color("1c1a18"), Color("d8a860"), Color("8a8a88")][rng.randi() % 5]
	var d := Node3D.new()
	var s := rng.randf_range(0.75, 1.25)
	d.scale = Vector3(s, s, s * rng.randf_range(0.9, 1.3))        # бывают и таксы
	root.add_child(d)
	_box(d, Vector3(0.2, 0.2, 0.5), Vector3(0, 0.36, 0), coat)
	_box(d, Vector3(0.21, 0.035, 0.21), Vector3(0, 0.44, -0.2), Color("d02030"))               # ошейник
	var head := Node3D.new()
	head.position = Vector3(0, 0.46, -0.27)
	d.add_child(head)
	_box(head, Vector3(0.18, 0.17, 0.18), Vector3(0, 0.05, -0.04), coat)
	_box(head, Vector3(0.1, 0.08, 0.12), Vector3(0, 0.01, -0.16), coat.darkened(0.15))
	_box(head, Vector3(0.035, 0.035, 0.035), Vector3(0, 0.03, -0.225), Color("101010"))
	for sx in [-1.0, 1.0]:
		_box(head, Vector3(0.05, 0.11, 0.04), Vector3(0.075 * sx, 0.12, 0.0), coat.darkened(0.3))
	var tail := Node3D.new()
	tail.position = Vector3(0, 0.43, 0.24)
	tail.rotation.x = -0.6
	d.add_child(tail)
	_box(tail, Vector3(0.045, 0.2, 0.045), Vector3(0, 0.09, 0), coat)
	var legs: Array[Node3D] = []
	for p in [Vector3(-0.07, 0.28, -0.17), Vector3(0.07, 0.28, -0.17), Vector3(-0.07, 0.28, 0.17), Vector3(0.07, 0.28, 0.17)]:
		var hip := Node3D.new()
		hip.position = p
		d.add_child(hip)
		_box(hip, Vector3(0.065, 0.28, 0.065), Vector3(0, -0.14, 0), coat)
		legs.append(hip)
	return {"root": d, "legs": legs, "tail": tail, "head": head}


## Полицейский на электросамокате: жилет, шлем, мигалка
static func scooter_cop(root: Node3D, rng: RandomNumberGenerator) -> Dictionary:
	var holder := Node3D.new()
	root.add_child(holder)
	RiderModel.build_scooter(holder, Color("1a3aa8"))
	var r := human(holder, rng, Color("e8f020"), Color("1a1a2a"))
	var body: Node3D = r.body
	body.position = Vector3(0, 0.17, 0.06)
	_box(body, Vector3(0.43, 0.08, 0.25), Vector3(0, 1.2, 0), Color("c0c0c0"))                # светоотражающая полоса
	_box(body, Vector3(0.3, 0.16, 0.32), Vector3(0, 1.79, 0), Color("f4f4f4"))                # шлем
	_box(body, Vector3(0.3, 0.05, 0.1), Vector3(0, 1.74, -0.15), Color("101830"))             # визор
	var lamp := MeshInstance3D.new()
	var lm := BoxMesh.new()
	lm.size = Vector3(0.1, 0.07, 0.1)
	lamp.mesh = lm
	lamp.material_override = Build.unshaded(Color("2060ff"))
	lamp.position = Vector3(0, 1.9, 0)
	body.add_child(lamp)
	# Блокнот со штрафами — достаёт, когда поймал
	var pad := MeshInstance3D.new()
	var pm := BoxMesh.new()
	pm.size = Vector3(0.15, 0.2, 0.02)
	pad.mesh = pm
	pad.material_override = Build.unshaded(Color("fafafa"))
	pad.position = Vector3(0, -0.66, -0.07)
	pad.visible = false
	(r.arms[0] as Node3D).add_child(pad)
	return {"body": holder, "legs": r.legs, "arms": r.arms, "arm_fixed": [1.0, 1.0], "lamp": lamp, "no_walk": true,
		"rider": body, "pad": pad}


# ---------- Примитивы ----------

static func _box(parent: Node3D, size: Vector3, pos: Vector3, color: Color, rot := Vector3.ZERO, glow := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = Shapes.rounded(size)
	mi.material_override = Psx.color(color, glow)
	if glow == 0.0:
		mi.set_meta("c", color)        # NpcBake склеит такие детали в один меш
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


static func _cyl(parent: Node3D, r: float, h: float, pos: Vector3, color: Color, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var key := "%.3f|%.3f" % [r, h]
	if not _cyl_cache.has(key):
		var m := CylinderMesh.new()
		m.top_radius = r
		m.bottom_radius = r
		m.height = h
		m.radial_segments = 10
		m.rings = 1
		_cyl_cache[key] = m
	mi.mesh = _cyl_cache[key]
	mi.material_override = Psx.color(color)
	mi.set_meta("c", color)
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi
