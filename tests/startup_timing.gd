extends Node
## Замер запуска: godot --path . res://tests/startup_timing.tscn

func _ready() -> void:
	DayNight.start_mode = "day"
	var t0 := Time.get_ticks_msec()
	var ps := load("res://scenes/levels/catania_duomo.tscn") as PackedScene
	var t1 := Time.get_ticks_msec()
	var lvl := ps.instantiate()
	var t2 := Time.get_ticks_msec()
	add_child(lvl)
	var t3 := Time.get_ticks_msec()
	print("TIMING load=%d instantiate=%d add_child(_ready)=%d" % [t1 - t0, t2 - t1, t3 - t2])
	var prev := Time.get_ticks_msec()
	for i in 10:
		await get_tree().process_frame
		var now := Time.get_ticks_msec()
		print("TIMING frame%d=%d" % [i, now - prev])
		prev = now
	var tt := Time.get_ticks_msec()
	for i in 60:
		await get_tree().process_frame
	print("TIMING avg_frame_60=%d" % ((Time.get_ticks_msec() - tt) / 60))
	print("TIMING scripts: process=%.2f ms physics=%.2f ms" % [Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0])
	print("TIMING people: walkers=%d sitters=%d" % [get_tree().get_nodes_in_group("npc").size(), get_tree().get_nodes_in_group("sitter").size()])
	var RS := RenderingServer
	print("TIMING objects=%d draw_calls=%d primitives=%d" % [
		RS.get_rendering_info(RS.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME),
		RS.get_rendering_info(RS.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		RS.get_rendering_info(RS.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])
	# Эксперименты: что съедает кадр
	var life := lvl.find_child("CityLife", false, false) as Node3D
	# Каждый шаг отключает ещё что-то поверх предыдущих — видно, что сколько стоит
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Game.set_process(false)                    # автоподстройка разрешения не должна мешать замеру
	var vp := get_viewport()
	vp.scaling_3d_scale = 1.0
	var clock := lvl.find_child("DayNight", false, false) as DayNight
	clock.set_process(false)
	for exp in ["base", "night", "day_again", "no_glow", "no_shadow", "no_lights", "half_res", "no_npc", "no_city"]:
		match exp:
			"night": clock.set_time(DayNight.PHASE + 20.0)
			"day_again": clock.set_time(10.0)
			"no_glow":
				for we in lvl.find_children("*", "WorldEnvironment", true, false):
					we.environment.glow_enabled = false
			"no_shadow":
				for l in lvl.find_children("*", "DirectionalLight3D", true, false): l.shadow_enabled = false
			"no_lights":
				for l in lvl.find_children("*", "OmniLight3D", true, false): l.visible = false
			"half_res": vp.scaling_3d_scale = 0.5
			"no_npc": life.visible = false
			"no_city":
				for n in lvl.get_children():
					if n is Node3D and not (n is Camera3D):
						(n as Node3D).visible = false
		for i in 20: await get_tree().process_frame
		var t := Time.get_ticks_usec()
		for i in 60: await get_tree().process_frame
		print("TIMING exp %s: %.1f ms/кадр, вызовов %d, треугольников %d" % [exp, (Time.get_ticks_usec() - t) / 60000.0,
			RS.get_rendering_info(RS.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), RS.get_rendering_info(RS.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])
	Game.set_process(true)
	# Сколько стоит логика (без отрисовки это видно в --headless): всё, без толпы, без рынка и птиц
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.physics_ticks_per_second = 60
	for exp in ["all", "no_crowd_logic", "no_extras_logic"]:
		match exp:
			"no_crowd_logic": life.process_mode = Node.PROCESS_MODE_DISABLED
			"no_extras_logic":
				for n in lvl.get_children():
					if n is FishMarket or n is Pigeons:
						n.process_mode = Node.PROCESS_MODE_DISABLED
		for i in 10: await get_tree().process_frame
		var t := Time.get_ticks_usec()
		for i in 120: await get_tree().process_frame
		print("TIMING logic %s: %.2f ms/кадр (process %.2f, physics %.2f, fps %d)" % [exp, (Time.get_ticks_usec() - t) / 120000.0,
			Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
			Engine.get_frames_per_second()])
	var pl := lvl.find_child("Player", false, false) as Scooter
	var by_h := {}
	for e in pl._edges:
		var hk := "%.1f" % (e[0] as Vector3).y
		by_h[hk] = by_h.get(hk, 0) + 1
	print("TIMING grind edges=%d by height=%s" % [pl._edges.size(), by_h])
	var counts := {}
	_count(lvl, counts)
	print("TIMING nodes ", counts)
	for ch in lvl.get_children():
		var c2 := {}
		_count(ch, c2)
		if c2.get("MeshInstance3D", 0) > 30 or c2.get("OmniLight3D", 0) > 0:
			print("TIMING  child %s (%s): %s" % [ch.name, ch.get_class(), c2])
	get_tree().quit()


func _count(n: Node, c: Dictionary) -> void:
	var k := n.get_class()
	if k in ["MeshInstance3D", "OmniLight3D", "SpotLight3D", "Skeleton3D", "GPUParticles3D", "CPUParticles3D", "DirectionalLight3D", "Area3D"]:
		c[k] = c.get(k, 0) + 1
	for ch in n.get_children():
		_count(ch, c)
