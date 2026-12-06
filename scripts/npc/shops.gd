class_name Shops
extends Node3D
## Магазинчики в первых этажах: вывеска, дверь, витрина, маркиза, лоток с товаром,
## продавец у двери и покупатели. Весь магазин — один меш.
## Маркиза и лоток твёрдые: на лоток можно запрыгнуть, с него — на маркизу,
## по кромкам скользить.

const KINDS := [
	{"sign": "GELATERIA", "color": Color("f06aa8"), "goods": [Color("f8c8d8"), Color("c8f0d0"), Color("f8e8a0"), Color("b08060")]},
	{"sign": "FRUTTA", "color": Color("3aa050"), "goods": [Color("e83a2a"), Color("f0a020"), Color("f0e040"), Color("6ac040")]},
	{"sign": "SOUVENIR", "color": Color("2a6ad8"), "goods": [Color("e8e0d0"), Color("d83a3a"), Color("3a8ad8"), Color("f0c030")]},
	{"sign": "PANIFICIO", "color": Color("b8823a"), "goods": [Color("d8a860"), Color("c89048"), Color("e8c890"), Color("a87038")]},
	{"sign": "FIORI", "color": Color("8a4ac0"), "goods": [Color("f04a8a"), Color("f0d030"), Color("e83030"), Color("f8f8f8")]},
	{"sign": "EDICOLA", "color": Color("d03030"), "goods": [Color("f8f8f8"), Color("3a6ad0"), Color("f0d040"), Color("e06030")]},
	{"sign": "PIZZA AL TAGLIO", "color": Color("e87820"), "goods": [Color("e8b860"), Color("d83a28"), Color("f0d070"), Color("e8b860")]},
	{"sign": "TABACCHI", "color": Color("1a3a7a"), "goods": [Color("f8f8f8"), Color("d03030"), Color("3aa050"), Color("f0c030")]},
	{"sign": "BAR", "color": Color("6a3a20"), "goods": [Color("ff8a30"), Color("f8f8f8"), Color("6a3a20"), Color("f0d070")]},
]
const WIDTH := 4.4
const AWNING_DEPTH := 1.5
const AWNING_Y := 2.75

## Магазины: [[точка у стены на земле, куда смотрит фасад, номер вида из KINDS], ...]
var fronts: Array = []
var seed_value := 5

var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = seed_value
	for f in fronts:
		_build(f[0], f[1], f[2])


func _build(at: Vector3, facing: Vector3, kind: int) -> void:
	var k: Dictionary = KINDS[kind % KINDS.size()]
	# Местные оси: -Z — от стены на улицу, X — вдоль стены
	var holder := Node3D.new()
	holder.position = at
	holder.rotation.y = atan2(-facing.x, -facing.z)
	add_child(holder)
	var tint: Color = k.color
	NpcModels._box(holder, Vector3(1.1, 2.2, 0.06), Vector3(-1.2, 1.1, -0.03), Color("2a1c14"), Vector3.ZERO)      # дверь
	NpcModels._box(holder, Vector3(2.2, 1.5, 0.05), Vector3(0.75, 1.55, -0.025), Color("203448"))                  # витрина
	NpcModels._box(holder, Vector3(2.4, 0.12, 0.2), Vector3(0.75, 0.76, -0.08), Color("e8e0d0"))                  # подоконник
	NpcModels._box(holder, Vector3(WIDTH, 0.6, 0.14), Vector3(0, 3.35, -0.06), tint)                              # вывеска
	NpcModels._box(holder, Vector3(WIDTH + 0.1, 0.08, 0.16), Vector3(0, 3.02, -0.07), Color("f4f0e4"))
	# Маркиза в полоску: наклонена к улице
	var stripes := 6
	for i in stripes:
		var x := -WIDTH * 0.5 + (i + 0.5) * WIDTH / stripes
		NpcModels._box(holder, Vector3(WIDTH / stripes, 0.06, AWNING_DEPTH), Vector3(x, AWNING_Y, -AWNING_DEPTH * 0.5 - 0.05),
			tint if i % 2 == 0 else Color("f4f0e4"), Vector3(-0.12, 0, 0))
	# Лоток с товаром под витриной
	NpcModels._box(holder, Vector3(2.2, 0.8, 0.06), Vector3(0.75, 0.4, -0.62), Color("8a6a44"))
	NpcModels._box(holder, Vector3(2.2, 0.06, 0.6), Vector3(0.75, 0.8, -0.33), Color("a88458"))
	var goods: Array = k.goods
	for i in 8:
		var gx := 0.75 + (i % 4 - 1.5) * 0.5
		var gz := -0.2 - (i / 4) * 0.26
		NpcModels._box(holder, Vector3(0.36, 0.16 + 0.05 * (i % 3), 0.2), Vector3(gx, 0.9, gz), goods[(i + kind) % goods.size()])
	NpcBake.flatten(holder)
	NpcBake.collapse(holder, false)

	# Твёрдые части: маркиза и лоток
	_solid(holder, Vector3(WIDTH, 0.12, AWNING_DEPTH), Vector3(0, AWNING_Y, -AWNING_DEPTH * 0.5 - 0.05), -0.12)
	_solid(holder, Vector3(2.2, 0.83, 0.62), Vector3(0.75, 0.415, -0.33), 0.0)

	var label := Label3D.new()
	label.text = k.sign
	label.font_size = 64
	label.pixel_size = 0.0055
	label.modulate = Color("fff8e8")
	label.outline_size = 0
	label.position = Vector3(0, 3.35, -0.14)
	label.rotation.y = PI                     # текст читается с улицы
	label.visibility_range_end = 55.0
	holder.add_child(label)

	var xf := holder.transform
	if Props.instance:
		var props := Props.instance
		if kind % 2 == 0:
			props.add("box", xf * Vector3(2.5, 0, -0.45), holder.rotation.y + _rng.randf_range(-0.4, 0.4))
		if kind % 3 == 0:
			props.add("sign", xf * Vector3(-2.3, 0, -1.1), holder.rotation.y)
		if kind % 4 == 1 or kind == 4:
			props.add("pot", xf * Vector3(-1.95, 0, -0.35))
			props.add("pot", xf * Vector3(-0.45, 0, -0.35))
		if _rng.randf() < 0.3:
			props.add_suitcase(xf * Vector3(1.9 + _rng.randf_range(-0.3, 0.3), 0, -1.7), _rng.randf() * TAU, _rng)
	# Продавец у двери и покупатели у лотка
	var seller := Sitter.create(xf * Vector3(-1.2, 0, -0.75), facing, "talk" if _rng.randf() < 0.5 else "rest", _rng.randi(), false)
	seller.variant = "vendor"
	add_child(seller)
	for i in _rng.randi_range(0, 2):
		var buyer := Sitter.create(xf * Vector3(0.75 + _rng.randf_range(-0.8, 0.8), 0, -1.35 - _rng.randf() * 0.5), -facing,
			["talk", "phone", "film", "listen"][_rng.randi() % 4], _rng.randi(), false)
		add_child(buyer)


func _solid(holder: Node3D, size: Vector3, pos: Vector3, tilt: float) -> void:
	var body := StaticBody3D.new()
	body.position = pos
	body.rotation.x = tilt
	var col := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	col.shape = sh
	body.add_child(col)
	holder.add_child(body)
