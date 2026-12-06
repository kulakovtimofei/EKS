class_name GrindEdges
extends RefCounted
## Грани, по которым можно скользить (грайнд). Собираются один раз из статичной
## геометрии уровня, как бы она ни была построена:
##   широкие коробки (бордюры, плиты, ступени, ящики) — верхние рёбра;
##   узкие коробки (перила, заборы, спинки лавок) — осевая линия поверху;
##   цилиндры (чаши фонтанов, тумбы) — обод.
## Грань годится, если над ней свободно, а сбоку есть перепад высоты.

const MIN_LEN := 1.2      # короче — не грань, а мелочь
const MIN_DROP := 0.12    # перепад сбоку, с которого это уже бордюр
const MAX_DROP := 4.0     # выше не запрыгнуть — крыши не считаем
const THIN := 0.5         # уже — считаем перилами
const RING_SEGMENTS := 16


## Возвращает массив граней: [[a: Vector3, b: Vector3], ...] в мировых координатах.
static func collect(root: Node, space: PhysicsDirectSpaceState3D, exclude: Array[RID] = []) -> Array:
	var out := []
	for body in root.find_children("*", "StaticBody3D", true, false):
		for cs in body.get_children():
			if not (cs is CollisionShape3D) or cs.disabled or cs.shape == null:
				continue
			var xf: Transform3D = cs.global_transform
			if xf.basis.y.normalized().y < 0.97:
				continue                      # наклонные (рампы) пока не трогаем
			if cs.shape is BoxShape3D:
				_box(out, space, exclude, xf, (cs.shape as BoxShape3D).size * 0.5)
			elif cs.shape is CylinderShape3D:
				var c := cs.shape as CylinderShape3D
				if c.radius >= 0.8:
					_ring(out, space, exclude, xf, c.radius, c.height * 0.5)
	return out


static func _box(out: Array, space: PhysicsDirectSpaceState3D, exclude: Array[RID], xf: Transform3D, h: Vector3) -> void:
	var ax := (xf.basis.x * Vector3(1, 0, 1)).normalized()
	var az := (xf.basis.z * Vector3(1, 0, 1)).normalized()
	if minf(h.x, h.z) * 2.0 < THIN:
		# Перила: одна линия по центру, перепад проверяем сбоку от неё
		if h.x >= h.z:
			_add(out, space, exclude, xf * Vector3(-h.x, h.y, 0), xf * Vector3(h.x, h.y, 0), az, h.z + 0.3, MIN_LEN)
		else:
			_add(out, space, exclude, xf * Vector3(0, h.y, -h.z), xf * Vector3(0, h.y, h.z), ax, h.x + 0.3, MIN_LEN)
		return
	for s in [-1.0, 1.0]:
		_add(out, space, exclude, xf * Vector3(-h.x, h.y, s * h.z), xf * Vector3(h.x, h.y, s * h.z), az * s, 0.3, MIN_LEN)
		_add(out, space, exclude, xf * Vector3(s * h.x, h.y, -h.z), xf * Vector3(s * h.x, h.y, h.z), ax * s, 0.3, MIN_LEN)


static func _ring(out: Array, space: PhysicsDirectSpaceState3D, exclude: Array[RID], xf: Transform3D, r: float, hy: float) -> void:
	for i in RING_SEGMENTS:
		var a0 := TAU * i / RING_SEGMENTS
		var a1 := TAU * (i + 1) / RING_SEGMENTS
		var am := (a0 + a1) * 0.5
		var outward := (xf.basis * Vector3(cos(am), 0, sin(am))).normalized()
		_add(out, space, exclude, xf * Vector3(cos(a0) * r, hy, sin(a0) * r), xf * Vector3(cos(a1) * r, hy, sin(a1) * r), outward, 0.3, 0.2)


static func _add(out: Array, space: PhysicsDirectSpaceState3D, exclude: Array[RID], a: Vector3, b: Vector3, outward: Vector3, side: float, min_len: float) -> void:
	if a.distance_to(b) < min_len:
		return
	for f in [0.3, 0.7]:
		var m := a.lerp(b, f)
		if _blocked(space, exclude, m + Vector3.UP * 0.45, 0.25):
			return                            # над гранью что-то стоит
		var beside := m + outward * side
		if _blocked(space, exclude, beside + Vector3.UP * 0.3, 0.2):
			return                            # вплотную стена или плита повыше
		var q := PhysicsRayQueryParameters3D.create(beside + Vector3.UP * 0.05, beside + Vector3.DOWN * (MAX_DROP + 0.5))
		q.exclude = exclude
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			return                            # край мира или слишком высоко
		var drop: float = m.y - (hit.position as Vector3).y
		if drop < MIN_DROP or drop > MAX_DROP:
			return
	out.append([a, b])


static func _blocked(space: PhysicsDirectSpaceState3D, exclude: Array[RID], at: Vector3, radius: float) -> bool:
	var sh := SphereShape3D.new()
	sh.radius = radius
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = sh
	q.transform = Transform3D(Basis.IDENTITY, at)
	q.exclude = exclude
	return not space.intersect_shape(q, 1).is_empty()
