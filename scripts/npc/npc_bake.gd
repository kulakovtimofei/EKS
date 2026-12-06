class_name NpcBake
extends RefCounted
## Склейка деталей персонажа. Строители NPC собирают человека из десятка
## цветных деталей; здесь они сливаются в меши с цветом в вершинах.
##   flatten  — все детали одного «сустава» (корпус, нога, рука) → один меш.
##              Вместо ~11 вызовов отрисовки на человека получается 5,
##              а одинаковые конечности делят один меш на всех.
##   collapse — весь человек целиком → ещё один, «дальний» меш. Вблизи рисуются
##              подвижные суставы, издалека — один неподвижный меш (1 вызов).
##              Переключает сам движок по расстоянию до камеры.
## Деталь участвует в склейке, если у неё есть метка "c" (её цвет).

const NEAR_END := 28.0       # до сюда — подвижные суставы, дальше — один меш
const FAR := 90.0            # дальше этого человека не рисуем
const FAR_WEB := 65.0

static var _cache := {}
static var _arrays := {}      # геометрия исходных деталей: читать её с видеокарты дорого
static var _baked := {}       # id готового меша -> [вершины, нормали, цвета] для collapse
static var _mat: StandardMaterial3D


static func material() -> StandardMaterial3D:
	if _mat == null:
		_mat = Psx.color(Color.WHITE).duplicate()
		_mat.vertex_color_use_as_albedo = true
		_mat.vertex_color_is_srgb = true
	return _mat


static func far_distance() -> float:
	return FAR_WEB if OS.has_feature("web") else FAR


static func flatten(root: Node3D) -> void:
	var tops: Array[MeshInstance3D] = []
	var parts := []                       # [меш, трансформ относительно root, цвет]
	for c in root.get_children():
		if c is MeshInstance3D:
			if c.has_meta("c"):
				tops.append(c)
				_gather(c, c.transform, parts)
		elif c is Node3D:
			flatten(c)
	if parts.is_empty():
		return
	var key := ""
	for p in parts:
		var o: Vector3 = (p[1] as Transform3D).origin
		var e: Vector3 = (p[1] as Transform3D).basis.get_euler()
		var s: Vector3 = (p[1] as Transform3D).basis.get_scale()
		key += "%d|%s|%s|%s|%s;" % [(p[0] as Mesh).get_instance_id(), o.snappedf(0.001), e.snappedf(0.001),
			s.snappedf(0.001), (p[2] as Color).to_html()]
	var mesh: ArrayMesh = _cache.get(key)
	if mesh == null:
		mesh = _merge(parts)
		_cache[key] = mesh
	for p in tops:
		root.remove_child(p)
		p.free()
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = material()
	mi.set_meta("baked", true)
	mi.visibility_range_end = far_distance()
	if OS.has_feature("web"):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)


## Дальний меш: всё, что склеено под root (в текущей позе), одним куском.
## keep_near = true — суставы остаются для вида вблизи (до near_end метров);
## false — остаётся только общий меш (для неподвижных вещей).
## Узлы с top_level (собака на поводке) пропускаются — у них своя жизнь.
static func collapse(root: Node3D, keep_near := true, near_end := NEAR_END) -> void:
	var found: Array[MeshInstance3D] = []
	_find_baked(root, root, found)
	if found.size() < 2 and keep_near:
		return
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var inv := root.global_transform.affine_inverse()
	for mi in found:
		var data: Array = _baked[mi.mesh.get_instance_id()]
		var xf := inv * mi.global_transform
		verts.append_array(xf * (data[0] as PackedVector3Array))
		normals.append_array(Transform3D(xf.basis.orthonormalized(), Vector3.ZERO) * (data[1] as PackedVector3Array))
		colors.append_array(data[2])
		if keep_near:
			mi.visibility_range_end = near_end
		else:
			mi.get_parent().remove_child(mi)
			mi.free()
	var far := MeshInstance3D.new()
	far.mesh = _mesh(verts, normals, colors, false)
	far.material_override = material()
	far.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if keep_near or OS.has_feature("web") else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	far.visibility_range_begin = near_end if keep_near else 0.0
	far.visibility_range_end = far_distance()
	root.add_child(far)


static func _find_baked(n: Node, root: Node, out: Array[MeshInstance3D]) -> void:
	for c in n.get_children():
		if c is Node3D and (c as Node3D).top_level and c != root:
			continue
		if c is MeshInstance3D and c.has_meta("baked"):
			out.append(c)
		_find_baked(c, root, out)


## Деталь и вложенные в неё детали (глаза на голове и т. п.)
static func _gather(mi: MeshInstance3D, xf: Transform3D, out: Array) -> void:
	out.append([mi.mesh, xf, mi.get_meta("c")])
	for c in mi.get_children():
		if c is MeshInstance3D and c.has_meta("c"):
			_gather(c, xf * (c as MeshInstance3D).transform, out)


## Вершины и нормали детали списком треугольников, без индексов: [вершины, нормали]
static func _unindexed(src: Mesh) -> Array:
	var arr := src.surface_get_arrays(0)
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var idx = arr[Mesh.ARRAY_INDEX]
	if idx == null or idx.is_empty():
		return [v, n]
	var ov := PackedVector3Array()
	var on := PackedVector3Array()
	ov.resize(idx.size())
	on.resize(idx.size())
	for i in idx.size():
		ov[i] = v[idx[i]]
		on[i] = n[idx[i]]
	return [ov, on]


## Готовый меш из деталей [[меш, трансформ, цвет], ...] — для тех, кому нужен сам меш
static func merged(parts: Array) -> ArrayMesh:
	return _merge(parts)


static func _merge(parts: Array) -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	for p in parts:
		var src: Mesh = p[0]
		var id := src.get_instance_id()
		if not _arrays.has(id):
			_arrays[id] = _unindexed(src)
		var arr: Array = _arrays[id]
		var xf: Transform3D = p[1]
		var v: PackedVector3Array = arr[0]
		var n: PackedVector3Array = arr[1]
		verts.append_array(xf * v)
		normals.append_array(Transform3D(xf.basis.orthonormalized(), Vector3.ZERO) * n)
		var col := PackedColorArray()
		col.resize(v.size())
		col.fill(p[2])
		colors.append_array(col)
	return _mesh(verts, normals, colors, true)


static func _mesh(verts: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray, remember: bool) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	if remember:
		_baked[mesh.get_instance_id()] = [verts, normals, colors]
	return mesh
