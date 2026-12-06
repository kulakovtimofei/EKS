extends Node
## Снимок экрана уровня:
## godot --path . res://tests/screenshot.tscn -- <out.png> [ракурс]
## Ракурсы: start, cathedral, fountain, uzeda, etnea, market

const VIEWS := {
	"start": [Vector3(4, 0.3, 32), 0.0],
	"cathedral": [Vector3(-2, 0.3, 2), -PI * 0.5],
	"fountain": [Vector3(10, 0.3, 4), PI * 0.3],
	"uzeda": [Vector3(20, 0.3, 20), PI],
	"etnea": [Vector3(30, 0.3, -20), -0.25],
	"market": [Vector3(-15, 0.3, 40), PI],
	"lineup": [Vector3(4, 0.3, 30), 0.0],
	"cafe": [Vector3(-25, 0.3, -1), PI * 0.5],
	"music": [Vector3(-3, 0.3, 14.5), PI],
	"stalls": [Vector3(-13.5, 0.3, 65), PI * 0.62],
	"crowd": [Vector3(6, 0.3, 6), PI * 0.5],
	"street": [Vector3(-52, 0.3, -28), PI * 0.5],
	"bins": [Vector3(-32.6, 0.3, 40.6), PI * 0.5],
	"bench": [Vector3(-2, 0.3, -1), PI * 0.5],
	"terrace": [Vector3(-27, 0.3, 4), PI * 0.5],
	"south": [Vector3(-9, 0.3, 36), PI],
	"isle": [Vector3(-27, 0.3, 32), 0.0],
}


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	# «night» третьим аргументом — заезд с самого начала ночной (ночная толпа, закрытый рынок)
	DayNight.start_mode = "night" if args.size() > 2 and args[2] == "night" else "day"
	add_child((load("res://scenes/levels/catania_duomo.tscn") as PackedScene).instantiate())
	var out := args[0] if args.size() > 0 else "user://shot.png"
	var view: Array = VIEWS.get(args[1] if args.size() > 1 else "start", VIEWS.start)
	var player := find_child("Player", true, false) as Scooter
	await get_tree().process_frame
	player.global_position = view[0]
	player.rotation.y = view[1]
	player._heading_yaw = view[1]
	var cam := find_child("Camera", true, false) as ChaseCamera
	cam._yaw = view[1]
	cam.global_position = player.global_position + Vector3(sin(view[1]), 0, cos(view[1])) * 3.6 + Vector3.UP * 1.4
	if args.size() > 1 and args[1] == "lineup":
		cam.set_process(false)
		cam.global_position = player.global_position + Vector3(0, 1.1, 0.4)
		cam.look_at(player.global_position + Vector3(0, 0.8, -3.2))
		cam.fov = 50.0
	if args.size() > 1 and args[1] == "lineup":
		# Типажи толпы в ряд перед камерой, лицом к ней
		var rng := RandomNumberGenerator.new()
		var kinds := ["alt_girl", "grandpa_tweed", "grandpa_cap"]
		for i in kinds.size():
			var n := Node3D.new()
			n.position = player.global_position + Vector3(-1.3 + i * 1.3, -0.3, -3.2)
			n.rotation.y = PI
			add_child(n)
			var parts := NpcCharacters.build(kinds[i], n, rng)
			if i == 0:
				# середина шага: левая нога вперёд, правая рука вперёд
				parts.legs[0].rotation.x = 0.5
				parts.legs[1].rotation.x = -0.5
				parts.arms[0].rotation.x = -0.4
				parts.arms[1].rotation.x = 0.4
		player.visible = false
	if args.size() > 2 and args[2] == "menu":
		for i in 60:
			await get_tree().process_frame
		Game.add_score(4200)
		Game.menu.open()
		for i in 10:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(out)
		get_tree().quit()
		return
	if args.size() > 2 and args[2] in ["night", "dusk", "dawn"]:
		# Время суток: night, dusk (середина заката)
		var clock := find_child("DayNight", true, false) as DayNight
		clock.set_time({"night": DayNight.PHASE + 30.0, "dusk": DayNight.DAY + DayNight.DUSK * 0.5,
			"dawn": DayNight.PHASE + DayNight.NIGHT + DayNight.DAWN * 0.5}[args[2]])
		clock.set_process(false)
		for i in 90:
			await get_tree().process_frame
		clock.set_time(clock.time)
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(out)
		get_tree().quit()
		return
	if args.size() > 2 and args[2] in ["bail", "arrest"]:
		# Живые сцены: падение с самоката (кадр через frames кадров) и штраф
		var frames := int(args[3]) if args.size() > 3 else 30
		find_child("CityLife", true, false).free()
		cam.set_process(false)
		cam.fov = 50.0
		var fwd := Vector3(-sin(view[1]), 0, -cos(view[1]))
		var side := Vector3(cos(view[1]), 0, -sin(view[1]))
		for i in 20:
			await get_tree().physics_frame
		if args[2] == "bail":
			player.speed = 7.0
			for i in 5:
				await get_tree().physics_frame
			player._bail()
		else:
			var g := NavGraph.new()
			g.add_polyline([player.global_position + fwd * 6.0, player.global_position + fwd * 6.3])
			var cop := Walker.create(Walker.Kind.COP, g, 0, 3, 0.0)
			add_child(cop)
			cop.global_position = player.global_position + fwd * 0.8
		for i in frames:
			await get_tree().physics_frame
		var focus := player.camera_target() + Vector3.UP * 0.9 + (fwd * 1.1 if args[2] == "arrest" else Vector3.ZERO)
		cam.global_position = focus + side * 4.6 + Vector3.UP * 0.7 + fwd * 1.0
		cam.look_at(focus)
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(out)
		get_tree().quit()
		return
	if args.size() > 2:
		# Поза трюка крупным планом сбоку: superman, nofoot, whip, flip, grind
		player.set_physics_process(false)
		player.airborne = args[2] != "grind"
		player.global_position.y += 0.0 if args[2] == "grind" else 1.2
		match args[2]:
			"superman", "nofoot":
				player._grab = args[2]
				player._grab_pose = args[2]
				player._grab_blend = 1.0
			"whip": player._spins["deck"] = {"kind": "whip", "p": 0.4, "n": 1, "action": "trick"}
			"flip": player._spins["body"] = {"kind": "back", "p": 0.3, "n": 1, "action": "trick"}
			"grind":
				player.grinding = true
				player._grind_stance = PI * 0.5
		for i in 40:
			player._animate(0.05)
		cam.set_process(false)
		var side := Vector3(cos(view[1]), 0, -sin(view[1]))
		cam.global_position = player.global_position + side * 3.2 + Vector3.UP * 1.1
		cam.look_at(player.global_position + Vector3.UP * 0.9)
		cam.fov = 45.0
	for i in 90:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out)
	get_tree().quit()
