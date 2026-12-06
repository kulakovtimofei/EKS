class_name Pigeons
extends Node3D
## Стая птиц на площади: голуби (или чайки у рынка). Клюют и топчутся на месте,
## от самоката разом взлетают, делают круг и садятся обратно.
## Вся стая — один вызов отрисовки (MultiMesh); далеко от игрока не обновляется.

const SCARE_DIST := 5.5
const ACTIVE_DIST := 70.0

var count := 16
var spread := 3.5
var tint := Color("8a909c")          # сизый голубь; чайка — почти белая
var seed_value := 3

var _rng := RandomNumberGenerator.new()
var _mm: MultiMesh
var _home := PackedVector3Array()
var _pos := PackedVector3Array()
var _vel := PackedVector3Array()
var _yaw := PackedFloat32Array()
var _timer := PackedFloat32Array()     # в полёте: сколько ещё кружить; на земле: до следующего шажка
var _flying := PackedByteArray()
var _airborne := 0
var _calm := 0.0
var _tick := 0
var _player: Scooter


func _ready() -> void:
	_rng.seed = seed_value
	var dark := tint.darkened(0.35)
	var mesh := NpcBake.merged([
		[Shapes.rounded(Vector3(0.12, 0.11, 0.22)), Transform3D(Basis.IDENTITY, Vector3(0, 0.09, 0)), tint],
		[Shapes.rounded(Vector3(0.075, 0.075, 0.08)), Transform3D(Basis.IDENTITY, Vector3(0, 0.17, -0.1)), dark],
		[Shapes.rounded(Vector3(0.02, 0.02, 0.04)), Transform3D(Basis.IDENTITY, Vector3(0, 0.165, -0.155)), Color("e8a030")],
		[Shapes.rounded(Vector3(0.08, 0.02, 0.12)), Transform3D(Basis.IDENTITY, Vector3(0, 0.09, 0.15)), dark],
		[Shapes.rounded(Vector3(0.2, 0.015, 0.12)), Transform3D(Basis.IDENTITY, Vector3(0.14, 0.11, 0.01)), tint.lightened(0.15)],
		[Shapes.rounded(Vector3(0.2, 0.015, 0.12)), Transform3D(Basis.IDENTITY, Vector3(-0.14, 0.11, 0.01)), tint.lightened(0.15)],
	])
	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.mesh = mesh
	_mm.instance_count = count
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = _mm
	mmi.material_override = NpcBake.material()
	mmi.custom_aabb = AABB(Vector3(-30, -1, -30), Vector3(60, 25, 60))
	add_child(mmi)
	for i in count:
		var a := _rng.randf() * TAU
		var h := Vector3(cos(a), 0, sin(a)) * sqrt(_rng.randf()) * spread
		_home.append(h)
		_pos.append(h)
		_vel.append(Vector3.ZERO)
		_yaw.append(_rng.randf() * TAU)
		_timer.append(_rng.randf() * 3.0)
		_flying.append(0)
		_place(i, 0.0)


func _place(i: int, flap: float) -> void:
	# На земле крылья сложены (сжаты по X), в полёте машут
	var sx := 0.32 if _flying[i] == 0 else 1.0 + 0.45 * sin(flap)
	var b := Basis(Vector3.UP, _yaw[i]).scaled(Vector3(sx, 1.0, 1.0))
	_mm.set_instance_transform(i, Transform3D(b, _pos[i]))


func _process(delta: float) -> void:
	if not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group("player") as Scooter
		if _player == null:
			return
	var rel := _player.global_position - global_position
	var dist := Vector2(rel.x, rel.z).length()
	if dist > ACTIVE_DIST and _airborne == 0:
		return
	_calm = maxf(0.0, _calm - delta)
	_tick += 1

	# Самокат въехал в стаю — все разом вверх и в стороны от него
	if _airborne == 0 and _calm <= 0.0 and dist < spread + SCARE_DIST and rel.y < 3.0 and absf(_player.speed) > 1.5:
		_calm = 12.0
		for i in count:
			var away := _pos[i] - rel
			away.y = 0.0
			away = away.normalized() if away.length() > 0.05 else Vector3(1, 0, 0)
			_vel[i] = away * _rng.randf_range(4.0, 7.5) + Vector3.UP * _rng.randf_range(4.0, 7.0)
			_timer[i] = _rng.randf_range(5.0, 8.5)
			_flying[i] = 1
		_airborne = count
		Game.combo_add("Разогнал птиц", 60)

	if _airborne > 0:
		var t := Time.get_ticks_msec() * 0.03
		for i in count:
			if _flying[i] == 0:
				continue
			_timer[i] -= delta
			var p := _pos[i]
			var v := _vel[i]
			if _timer[i] > 2.5:
				# Кружат над площадью на высоте
				var want := Vector3(-p.z, 0, p.x).normalized() * 6.0 + (Vector3(0, 9.0 + (i % 5), 0) - Vector3(0, p.y, 0)) * 0.8 - Vector3(p.x, 0, p.z) * 0.15
				v = v.lerp(want, clampf(1.5 * delta, 0.0, 1.0))
			else:
				# Возвращаются на своё место
				var to := _home[i] + Vector3.UP * 0.02 - p
				v = v.lerp(to.normalized() * minf(7.0, to.length() * 2.5 + 0.5), clampf(4.0 * delta, 0.0, 1.0))
				if to.length() < 0.25 or _timer[i] < -3.0:
					p = _home[i]
					v = Vector3.ZERO
					_flying[i] = 0
					_airborne -= 1
					_timer[i] = _rng.randf() * 3.0
			p += v * delta
			_pos[i] = p
			_vel[i] = v
			if Vector2(v.x, v.z).length() > 0.3:
				_yaw[i] = atan2(-v.x, -v.z)
			_place(i, t + i * 1.7)
		return

	# На земле: изредка шажок и поворот — обновляем не каждый кадр
	if _tick % 4 != 0:
		return
	for i in count:
		_timer[i] -= delta * 4.0
		if _timer[i] <= 0.0:
			_timer[i] = _rng.randf_range(0.6, 3.5)
			_yaw[i] += _rng.randf_range(-1.2, 1.2)
			var step := _pos[i] + Vector3(-sin(_yaw[i]), 0, -cos(_yaw[i])) * 0.12
			if step.distance_to(_home[i]) < 0.8:
				_pos[i] = step
			_place(i, 0.0)
