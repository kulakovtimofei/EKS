class_name Musician
extends Node3D
## Уличный музыкант с глюкофоном (язычковым барабаном). Сидит на табурете,
## стучит по лепесткам и играет бесконечную мелодию в ре-минорной пентатонике.
## Звук синтезируется кодом: у каждой ноты свой короткий сэмпл — синус
## с двумя обертонами и долгим затуханием, как у стального язычка.
## Звучит из точки на площади: чем ближе подъедешь, тем громче.
## Вокруг собираются слушатели.

const RATE := 16000
const NOTE_LEN := 1.3
const STEP := 0.27                     # длительность шага мелодии, с
## D3 A3 C4 D4 E4 F4 G4 A4 — строй «акэбоно», типичный для глюкофона
const SCALE := [146.83, 220.0, 261.63, 293.66, 329.63, 349.23, 392.0, 440.0]

var listeners := 6
var seed_value := 11

var _rng := RandomNumberGenerator.new()
var _voices: Array[AudioStreamPlayer3D] = []
var _parts := {}
var _clock := 0.0
var _step := 0
var _note := 3
var _hit := [0.0, 0.0]                 # замах каждой руки после удара
var _notes: Array[Label3D] = []
var _player: Scooter
var _tuned := 0


func _ready() -> void:
	_rng.seed = seed_value
	_build_player()
	_build_sound()
	_build_crowd()


func _build_player() -> void:
	# Табурет
	NpcModels._cyl(self, 0.2, 0.42, Vector3(0, 0.21, 0), Color("6a4a2a"))
	_parts = NpcModels.human(self, _rng, Color("7a3ab0"), Color("c8b890"))
	var body: Node3D = _parts.body
	body.position.y = 0.44 - 0.85 * body.scale.y + 0.09
	for l in _parts.legs:
		(l as Node3D).rotation.x = 1.45
	(_parts.legs[0] as Node3D).rotation.z = -0.25
	(_parts.legs[1] as Node3D).rotation.z = 0.25
	NpcModels._box(body, Vector3(0.3, 0.12, 0.3), Vector3(0, 1.78, 0), Color("e8a030"))          # вязаная шапка
	# Глюкофон на коленях: стальная «тарелка» с лепестками
	var drum := Node3D.new()
	drum.position = Vector3(0, 0.62, -0.38)
	add_child(drum)
	NpcModels._box(drum, Vector3(0.56, 0.22, 0.56), Vector3.ZERO, Color("3a6a8a"))
	for i in 8:
		var a := TAU * i / 8.0
		NpcModels._box(drum, Vector3(0.1, 0.02, 0.06), Vector3(cos(a) * 0.17, 0.1, sin(a) * 0.17), Color("9ac8e0"), Vector3(0, -a, 0))
	NpcModels._box(drum, Vector3(0.1, 0.02, 0.1), Vector3(0, 0.11, 0), Color("9ac8e0"))
	# Шляпа для монет
	var hat := Node3D.new()
	hat.position = Vector3(0, 0, -1.1)
	add_child(hat)
	NpcModels._cyl(hat, 0.24, 0.03, Vector3(0, 0.015, 0), Color("2a2a30"))
	NpcModels._cyl(hat, 0.14, 0.12, Vector3(0, 0.07, 0), Color("2a2a30"))
	for p in [Vector3(0.05, 0.14, 0.02), Vector3(-0.04, 0.14, -0.05), Vector3(0.0, 0.14, 0.07)]:
		NpcModels._cyl(hat, 0.03, 0.01, p, Color("f0c030"))
	NpcBake.flatten(self)
	# Нотки, которые всплывают над барабаном
	for i in 4:
		var n := Label3D.new()
		n.text = "♪" if i % 2 == 0 else "♫"
		n.font_size = 72
		n.pixel_size = 0.005
		n.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		n.modulate = [Color("ffe600"), Color("ff6ad0"), Color("6ae0ff"), Color("8aff6a")][i]
		n.outline_size = 10
		n.visible = false
		add_child(n)
		_notes.append(n)


func _build_sound() -> void:
	for f in SCALE:
		var p := AudioStreamPlayer3D.new()
		p.unit_size = 7.0
		p.max_distance = 70.0
		p.attenuation_filter_cutoff_hz = 20500.0
		p.position = Vector3(0, 0.7, -0.38)
		add_child(p)
		_voices.append(p)


## Один удар по язычку: основной тон + два обертона, быстрая атака, долгое затухание
static func _tone(freq: float) -> AudioStreamWAV:
	var n := int(RATE * NOTE_LEN)
	var data := PackedByteArray()
	data.resize(n * 2)
	var w := TAU * freq / RATE
	for i in n:
		var t := float(i) / RATE
		var env := minf(1.0, t * 400.0) * exp(-t * 3.2)
		var s := sin(w * i) + 0.32 * sin(w * 2.0 * i) * exp(-t * 6.0) + 0.12 * sin(w * 3.01 * i) * exp(-t * 10.0)
		data.encode_s16(i * 2, int(clampf(s * env * 0.55, -1.0, 1.0) * 32000.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.data = data
	return wav


func _build_crowd() -> void:
	# Слушатели полукругом перед музыкантом (он смотрит в -Z)
	for i in listeners:
		var a := -PI * 0.5 + (float(i) / maxf(1.0, listeners - 1.0) - 0.5) * 2.2 + _rng.randf_range(-0.12, 0.12)
		var r := _rng.randf_range(2.6, 3.8)
		var at := Vector3(cos(a) * r, 0, sin(a) * r)
		var s := Sitter.create(at, -at, "film" if _rng.randf() < 0.35 else "listen", _rng.randi(), false)
		add_child(s)


func _process(delta: float) -> void:
	if not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group("player") as Scooter
	if _tuned < SCALE.size():
		# Настраиваем по одной ноте за кадр, чтобы не задерживать загрузку уровня
		_voices[_tuned].stream = _tone(SCALE[_tuned])
		_tuned += 1
		return
	_clock += delta
	if _clock >= STEP:
		_clock -= STEP
		_play_step()
	# Руки: после удара рука подлетает и опускается обратно на лепесток
	var arms: Array = _parts.arms
	for i in 2:
		_hit[i] = maxf(0.0, _hit[i] - delta * 5.0)
		(arms[i] as Node3D).rotation.x = 0.95 + _hit[i] * 0.45
	(_parts.body as Node3D).rotation.z = sin(_step * 0.4 + _clock) * 0.04
	for n in _notes:
		if n.visible:
			n.position += Vector3(0.15, 0.9, 0) * delta
			n.modulate.a = maxf(0.0, n.modulate.a - delta * 0.9)
			if n.modulate.a <= 0.0:
				n.visible = false


## Мелодия: случайное блуждание по строю, на сильную долю — бас
func _play_step() -> void:
	_step += 1
	var strong := _step % 4 == 1
	if strong and _step % 8 == 1:
		_strike(0, 0)                               # бас D3 раз в два такта
	if _rng.randf() < (0.9 if strong else 0.6):
		_note = clampi(_note + _rng.randi_range(-2, 2), 1, SCALE.size() - 1)
		_strike(_note, _step % 2)


func _strike(note: int, hand: int) -> void:
	var v := _voices[note]
	v.volume_db = _rng.randf_range(-5.0, 0.0)
	v.play()
	_hit[hand] = 1.0
	var n := _notes[_step % _notes.size()]
	n.position = Vector3(_rng.randf_range(-0.25, 0.25), 1.0, -0.38)
	n.modulate.a = 1.0
	n.visible = true
