extends Node
## Автотест езды без окна:
## godot --headless --path . res://tests/ride_test.tscn

var player: Scooter
var failures := 0


func _ready() -> void:
	DayNight.start_mode = "day"
	var scene: PackedScene = load("res://scenes/levels/test_park.tscn")
	add_child(scene.instantiate())
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _check(cond: bool, msg: String) -> void:
	print(("OK   " if cond else "FAIL ") + msg)
	if not cond:
		failures += 1


func _tap(action: String, frames: int) -> void:
	Input.action_press(action)
	await _frames(frames)
	Input.action_release(action)


## Олли; boost > 0 — подбросить выше обычного (м/с вверх), чтобы хватило времени на трюк
func _hop(boost: float) -> void:
	await _tap("jump", 2)
	await _frames(4)
	if boost > 0.0:
		player.velocity.y = boost


func _bailed_within(frames: int) -> bool:
	var b := false
	for i in frames:
		await get_tree().physics_frame
		b = b or player.bailed
	return b


func _run() -> void:
	await _frames(10)
	player = find_child("Player", true, false) as Scooter
	# Толпу убираем, чтобы проверки были детерминированными
	find_child("CityLife", true, false).free()
	await _frames(30)
	_check(player.is_on_floor(), "стоит на земле, y=%.2f" % player.global_position.y)

	Input.action_press("push")
	await _frames(120)
	_check(player.speed > 8.0, "разгон: %.1f м/с" % player.speed)
	var z0 := player.global_position.z
	await _frames(30)
	_check(player.global_position.z < z0 - 2.0, "едет вперёд (-Z)")
	Input.action_release("push")

	# Олли
	Input.action_press("jump")
	await _frames(2)
	Input.action_release("jump")
	await _frames(10)
	_check(player.airborne, "олли: в воздухе, y=%.2f" % player.global_position.y)
	await _frames(60)
	_check(not player.airborne and not player.bailed, "чистое приземление после олли")

	# Олли + 360
	Input.action_press("push")
	await _frames(40)
	Input.action_release("push")
	Input.action_press("jump")
	await _frames(2)
	Input.action_release("jump")
	Input.action_press("turn_left")
	var spun := 0
	for i in 70:
		await get_tree().physics_frame
		if absf(player._air_yaw) >= TAU - 0.3:
			break
		spun = i
	Input.action_release("turn_left")
	print("     вращение: %.0f°" % rad_to_deg(player._air_yaw))
	await _frames(80)
	_check(not player.bailed or absf(player._air_yaw) < 0.01, "приземление после вращения обработано")

	# Трюк + замедление
	Engine.time_scale = 1.0
	Input.action_press("push")
	await _frames(40)
	Input.action_release("push")
	Input.action_press("jump")
	await _frames(2)
	Input.action_release("jump")
	await _frames(3)
	Input.action_press("slowmo")
	Input.action_press("trick")
	await _frames(2)
	Input.action_release("trick")
	await _frames(5)
	_check(Engine.time_scale < 0.5, "замедление включено: %.2f" % Engine.time_scale)
	Input.action_release("slowmo")
	await _frames(200)
	_check(Engine.time_scale == 1.0, "время вернулось к норме")
	_check(Game.total_score > 0, "очки за трюк начислены: %d" % Game.total_score)

	# Каждый трюк с обычного олли приземляется чисто
	for dir in ["", "push", "brake", "turn_left"]:
		player.respawn()
		await _frames(10)
		player.speed = 8.0
		Input.action_press("jump")
		await _frames(2)
		Input.action_release("jump")
		await _frames(4)
		if dir != "":
			Input.action_press(dir)
		Input.action_press("trick")
		await _frames(2)
		Input.action_release("trick")
		if dir != "":
			Input.action_release(dir)
		var bailed := false
		for i in 60:
			await get_tree().physics_frame
			bailed = bailed or player.bailed
		_check(not bailed, "трюк «%s» с обычного олли — чистая посадка" % (dir if dir != "" else "без направления"))

	# Разворот 180: руль зажат уже в воздухе
	player.respawn()
	await _frames(10)
	player.speed = 8.0
	Input.action_press("jump")
	await _frames(12)                    # держим — олли повыше
	Input.action_release("jump")
	await _frames(3)
	Input.action_press("turn_left")
	await _frames(13)
	Input.action_release("turn_left")
	var bailed2 := false
	for i in 60:
		await get_tree().physics_frame
		bailed2 = bailed2 or player.bailed
	_check(not bailed2, "разворот в воздухе — чистая посадка (автодоворот)")

	# Олли, упёршись в край плиты — прыжок должен уйти вверх
	player.respawn()
	await _frames(10)
	player.global_position = Vector3(0, 0.05, -12.9)   # вплотную к мануал-паду (z -14.5..-17.5) сзади
	player.rotation.y = 0.0
	player.speed = 0.0
	await _frames(10)
	Input.action_press("jump")
	await _frames(2)
	Input.action_release("jump")
	var peak := 0.0
	for i in 30:
		await get_tree().physics_frame
		peak = maxf(peak, player.global_position.y)
	_check(peak > 0.8, "олли у края бордюра уходит вверх: пик %.2f м" % peak)

	# K — пропеллер руля с обычного олли
	player.respawn()
	await _frames(10)
	player.speed = 8.0
	await _hop(0.0)
	await _tap("bars", 2)
	_check(player._spins.has("bars"), "K в воздухе крутит руль")
	_check(not await _bailed_within(60), "пропеллер руля — чистая посадка")

	# Держим J — второй оборот деки
	player.respawn()
	await _frames(10)
	player.speed = 8.0
	await _hop(13.0)
	Input.action_press("trick")
	var max_n := 0
	for i in 34:
		await get_tree().physics_frame
		if player._spins.has("deck"):
			max_n = maxi(max_n, player._spins.deck.n)
	Input.action_release("trick")
	_check(max_n == 2, "удержание J: оборотов деки %d" % max_n)
	_check(not await _bailed_within(120), "двойной вихрь — чистая посадка")

	# Грэб: W+K, подержал и отпустил
	player.respawn()
	await _frames(10)
	player.speed = 8.0
	await _hop(13.0)
	Input.action_press("push")
	Input.action_press("bars")
	await _frames(30)
	_check(player._grab == "superman" and Game.combo_tricks.has("Супермен"), "W+K — грэб «Супермен» засчитан")
	Input.action_release("bars")
	Input.action_release("push")
	_check(not await _bailed_within(120), "грэб отпущен вовремя — чистая посадка")

	# Грэб, не отпущенный до земли — падение
	player.respawn()
	await _frames(10)
	player.speed = 8.0
	await _hop(0.0)
	Input.action_press("brake")
	Input.action_press("bars")
	var fell := await _bailed_within(70)
	Input.action_release("bars")
	Input.action_release("brake")
	_check(fell, "грэб до самой земли — падение")
	await _frames(100)

	# Грайнд: летим вдоль грани — цепляемся, скользим, соскакиваем прыжком
	_check(player._edges.size() > 0, "грани для грайнда найдены: %d" % player._edges.size())
	var edge := -1
	for i in player._edges.size():
		var ea: Vector3 = player._edges[i][0]
		var eb: Vector3 = player._edges[i][1]
		if ea.distance_to(eb) > 3.5 and ea.y > 0.15 and ea.y < 1.2 and absf(ea.y - eb.y) < 0.01:
			edge = i
			break
	_check(edge >= 0, "есть длинная низкая грань для теста")
	if edge >= 0:
		var ea: Vector3 = player._edges[edge][0]
		var eb: Vector3 = player._edges[edge][1]
		var ed := (eb - ea).normalized()
		player.respawn()
		await _frames(10)
		Game.combo_drop()
		player.global_position = ea + ed * 0.4 + Vector3.UP * 0.7
		player.rotation.y = atan2(-ed.x, -ed.z)
		player.velocity = ed * 8.0
		player.speed = 8.0               # первый кадр ещё считается «на земле» и берёт скорость отсюда
		var caught := false
		for i in 40:
			await get_tree().physics_frame
			caught = caught or player.grinding
			if caught:
				break
		_check(caught, "зацепился за грань")
		var t0 := (player.global_position - ea).dot(ed)
		await _frames(12)
		var side_off := (player.global_position - ea - ed * (player.global_position - ea).dot(ed)).length()
		_check(player.grinding and (player.global_position - ea).dot(ed) > t0 + 1.0 and side_off < 0.05, "скользит вдоль грани, отклонение %.3f м" % side_off)
		_check(Game.combo_tricks.has("Грайнд") and Game.combo_points > 150.0, "грайнд в комбо, очки капают: %d" % int(Game.combo_points))
		await _tap("jump", 2)
		await _frames(3)
		_check(not player.grinding and player.airborne and player.velocity.y > 2.0, "прыжок — соскок с грани")
		_check(not await _bailed_within(120), "после соскока — чистая посадка")

	# Пустая батарея гасит накат
	player.respawn()
	await _frames(20)
	player.set_battery(0.0)
	player.speed = 12.0
	await _frames(120)
	_check(player.speed <= player.kick_max_speed + 0.1, "пустая батарея: накат 12 м/с упал до %.1f" % player.speed)

	# Батарея: на нуле мотор не тянет, только толчки ногой
	player.respawn()
	await _frames(20)
	player.set_battery(0.0)
	Input.action_press("push")
	await _frames(240)
	_check(player.speed <= player.kick_max_speed + 0.1 and player.speed > 2.0, "пустая батарея: толкаемся, %.1f м/с" % player.speed)
	player.respawn()
	await _frames(10)
	player.set_battery(1.0)
	await _frames(90)
	_check(player.speed > 10.0, "полная батарея: мотор тянет, %.1f м/с" % player.speed)
	_check(player.battery < 1.0, "заряд расходуется: %.3f" % player.battery)

	# Пересадка на прокатный самокат
	player.speed = 0.0
	Input.action_release("push")
	await _frames(30)
	var pick := ScooterPickup.create(player.global_position + Vector3(0, 0, -1.0), 0.0, 0.8)
	add_child(pick)
	player.set_battery(0.1)
	await _frames(10)
	Input.action_press("interact")
	await _frames(2)
	Input.action_release("interact")
	await _frames(5)
	_check(absf(player.battery - 0.8) < 0.01 and absf(pick.charge - 0.1) < 0.01, "пересадка: заряд %.2f, оставленный %.2f" % [player.battery, pick.charge])
	pick.queue_free()

	# Столкновение с пешеходом на скорости
	player.respawn()
	await _frames(20)
	var g := NavGraph.new()
	var pp := player.global_position
	g.add_polyline([pp + Vector3(0, 0, -14), pp + Vector3(0, 0, -14.3)])
	var ped := Walker.create(Walker.Kind.PEDESTRIAN, g, 0, 1, 0.0)
	add_child(ped)
	ped.speed = 0.0
	ped._alert = 0.0                 # не уворачивается — проверяем именно удар
	Input.action_press("push")
	var ped_fell := false
	var rider_fell := false
	for i in 150:
		await get_tree().physics_frame
		ped_fell = ped_fell or ped._knocked > 0.0
		rider_fell = rider_fell or player.bailed
	Input.action_release("push")
	_check(ped_fell and not rider_fell, "врезался в прохожего: он упал, райдер едет дальше (%.1f м/с)" % player.speed)
	ped.queue_free()

	# Падение: райдер слетает с самоката отдельным телом, потом встаёт там, где упал
	player.respawn()
	await _frames(20)
	player.speed = 9.0
	await _frames(5)
	var from := player.global_position
	player._bail()
	await _frames(20)
	var flew := player._rag_on and player._rider.get_parent() == player._rag and player._rag.global_position.distance_to(player.global_position) > 0.5
	_check(flew, "падение: райдер отцепился и летит отдельно от самоката")
	await _frames(170)
	_check(not player.bailed and not player._rag_on and player._rider.get_parent() == player._pose, "после падения райдер снова на самокате")
	_check(player.global_position.distance_to(from) > 1.0 and player.global_position.y > -0.5 and player.global_position.y < 1.5,
		"самокат там, где райдер упал: %s" % player.global_position.snappedf(0.1))
	await _frames(30)
	_check(player.is_on_floor(), "после падения стоит на земле")

	# Полицейский на самокате: снимает с самоката, отчитывает, штрафует, отпускает
	player.respawn()
	await _frames(20)
	var score_before := Game.total_score
	var g3 := NavGraph.new()
	var p3 := player.global_position
	g3.add_polyline([p3 + Vector3(0, 0, -5), p3 + Vector3(0, 0, -5.3)])
	var cop := Walker.create(Walker.Kind.COP, g3, 0, 3, 0.0)
	add_child(cop)
	cop.speed = 0.0
	Input.action_press("push")
	var caught := false
	for i in 150:
		await get_tree().physics_frame
		caught = caught or player.arrested
		if caught:
			break
	Input.action_release("push")
	_check(caught and not player.bailed, "полицейский остановил, райдер не упал")
	await _frames(90)
	_check(player.arrested and player.speed == 0.0 and player._rider.position.x > 0.5, "райдер стоит рядом с самокатом, управление отключено")
	_check(cop._say != null and cop._say.visible and cop._parts.pad.visible, "полицейский с блокнотом отчитывает: «%s»" % cop._say.text)
	await _frames(int(Walker.ARREST_TIME * 60.0) - 60)
	_check(not player.arrested and player._rider.position.x < 0.01, "после штрафа райдер снова на самокате")
	_check(Game.total_score == score_before - Walker.FINE, "штраф списан: %d" % (Game.total_score - score_before))
	_check(absf(cop.global_position.y) < 0.15 and absf(player._rider.position.y) < 0.01,
		"после сцены никто не висит в воздухе: полицейский y=%.2f" % cop.global_position.y)

	# Поймали в прыжке: сцена ждёт приземления, полицейский встаёт на землю
	player.respawn()
	await _frames(20)
	cop._hit_cooldown = 0.0
	cop._arrest = 0.0
	cop.global_position = player.global_position + Vector3(0, 0, -2.5)
	player.global_position += Vector3(0, 0.6, 0)          # невысоко: падение сверху было бы отскоком, а не поимкой
	player.speed = 6.0
	var caught_air := false
	for i in 60:
		await get_tree().physics_frame
		caught_air = caught_air or player.arrested
	_check(caught_air, "полицейский поймал в прыжке")
	await _frames(40)
	_check(player.is_on_floor() and absf(cop.global_position.y) < 0.15,
		"сцена идёт на земле: райдер y=%.2f, полицейский y=%.2f" % [player.global_position.y, cop.global_position.y])
	await _frames(int(Walker.ARREST_TIME * 60.0) + 30)
	_check(not player.arrested and absf(cop.global_position.y) < 0.15, "после сцены оба на земле")
	Input.action_press("push")
	await _frames(60)
	Input.action_release("push")
	_check(player.speed > 3.0 and not player.arrested, "после штрафа можно ехать дальше: %.1f м/с" % player.speed)
	cop.queue_free()

	# Упал на прохожего сверху — отскок вместо падения
	player.respawn()
	await _frames(20)
	Game.combo_drop()
	var g2 := NavGraph.new()
	var p2 := player.global_position
	g2.add_polyline([p2 + Vector3(0, 0, -6), p2 + Vector3(0, 0, -6.3)])
	var ped2 := Walker.create(Walker.Kind.PEDESTRIAN, g2, 0, 2, 0.0)
	add_child(ped2)
	ped2.speed = 0.0
	await _frames(5)
	player.global_position = ped2.global_position + Vector3(0, 3.2, 0)
	player.speed = 0.0
	var bounced := false
	var fell2 := false
	for i in 90:
		await get_tree().physics_frame
		bounced = bounced or (player.velocity.y > 5.0 and i > 5)
		fell2 = fell2 or player.bailed
	_check(bounced and not fell2, "упал на прохожего сверху — отскочил, не упал")
	_check(ped2._knocked > 0.0 or Game.total_score > 0, "прохожий сбит прыжком сверху")
	ped2.queue_free()

	# Уличные мелочи: чемодан разлетается от самоката и потом лежит; баки твёрдые
	player.respawn()
	await _frames(20)
	Game.combo_drop()
	var props := Props.new()
	add_child(props)
	var rng2 := RandomNumberGenerator.new()
	var case_id := props.add_suitcase(player.global_position + Vector3(0, 0, -7), 0.0, rng2)
	props.add_bins(player.global_position + Vector3(0, 0, -16), 0.0)
	# Свеча «на столе»: стоит на высоте 0.75, падать должна на землю
	var candle_id := props.add("candle", player.global_position + Vector3(0, 0.75, -10.5), 0.0, Color.WHITE, player.global_position.y)
	Input.action_press("push")
	var flew_off := false
	for i in 120:
		await get_tree().physics_frame
		flew_off = flew_off or props._state[case_id] == Props.FLYING
	_check(flew_off and Game.combo_tricks.has("Чемодан в полёт") or Game.total_score > 0 and flew_off, "чемодан разлетелся от самоката")
	_check(not player.bailed and player.speed > 3.0, "чемодан самокат не остановил: %.1f м/с" % player.speed)
	# В баки упираемся (твёрдые), а запрыгнуть на них можно
	await _frames(120)
	Input.action_release("push")
	_check(player.global_position.z > p3.z - 16.0, "баки твёрдые: упёрся на z=%.1f" % player.global_position.z)
	player.global_position = p3 + Vector3(0, 2.2, -16)
	player.speed = 0.0
	player.velocity = Vector3.ZERO
	await _frames(60)
	_check(player.is_on_floor() and absf(player.global_position.y - Props.BIN_SIZE.y) < 0.15, "стоит на крышках баков: y=%.2f" % player.global_position.y)
	_check(props._state[case_id] == Props.LYING, "сбитый чемодан лежит")
	_check(props._state[candle_id] == Props.REST, "проехал под свечой, не задев: свеча на месте")
	# Пролетаем над «столом» — свеча улетает и падает на землю, а не зависает на высоте стола
	player.respawn()
	await _frames(10)
	player.global_position = p3 + Vector3(0, 1.1, -8.5)
	player.speed = 7.0
	await _frames(100)
	_check(props._state[candle_id] == Props.LYING and props._pos[candle_id].y < 0.3, "свеча сбита и лежит на земле: y=%.2f" % props._pos[candle_id].y)
	props.queue_free()

	# Ночь: темнеет, очки за комбо ×1.5; утром всё возвращается
	var clock := find_child("DayNight", true, false) as DayNight
	var sun_day := clock.sun.light_energy
	clock.set_process(false)
	clock.set_time(DayNight.DAY + DayNight.DUSK + 5.0)
	_check(clock.is_night() and clock.sun.light_energy < sun_day * 0.5 and Game.night_bonus == DayNight.NIGHT_BONUS,
		"ночь: солнце %.2f → %.2f, множитель ×%.1f" % [sun_day, clock.sun.light_energy, Game.night_bonus])
	Game.combo_drop()
	var before_night := Game.total_score
	Game.combo_add("Проба", 100.0)
	Game.combo_bank()
	_check(Game.total_score - before_night == 150, "ночью комбо на 100 очков даёт %d" % (Game.total_score - before_night))
	clock.set_time(DayNight.CYCLE - 0.01)
	clock.set_time(1.0)
	_check(not clock.is_night() and is_equal_approx(clock.sun.light_energy, sun_day) and Game.night_bonus == 1.0, "утро: свет и множитель как днём")
	_check(is_equal_approx(DayNight._factor(DayNight.DAY - 1.0), 0.0) and is_equal_approx(DayNight._factor(DayNight.PHASE + 1.0), 1.0)
		and is_equal_approx(DayNight._factor(DayNight.PHASE * 2.0 - 0.01), 0.0) and is_equal_approx(DayNight.CYCLE, 600.0),
		"смена каждые %d с: день, потом ночь" % int(DayNight.PHASE))
	clock.set_process(true)

	# Машина проезжает
	var rg := NavGraph.new()
	rg.add_polyline([Vector3(40, 0, 60), Vector3(40, 0, -60)])
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var car := Car.create(rg, rng)
	car.path = rg.route_points(PackedInt32Array([0, 1]), 0.0)
	add_child(car)
	await _frames(120)
	_check(is_instance_valid(car) and car.global_position.z < 50.0, "машина едет: z=%.1f" % car.global_position.z)

	print("ИТОГ: %s" % ("всё прошло" if failures == 0 else "%d провалов" % failures))
	get_tree().quit(failures)
