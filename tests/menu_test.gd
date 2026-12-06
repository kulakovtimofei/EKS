extends Node
## Автотест меню и времени суток на настоящем уровне:
## godot --headless --path . res://tests/menu_test.tscn
## Проверяет паузу, «Начать заново» (уровень строится с нуля, счёт обнуляется),
## случайный старт днём или ночью и то, что ночью людей больше, чем днём.

const LEVEL := "res://scenes/levels/catania_duomo.tscn"

var failures := 0


func _ready() -> void:
	if get_tree().current_scene == self:
		# Переезжаем из сцены в корень, чтобы пережить перезагрузку уровня
		var runner := Node.new()
		runner.set_script(load("res://tests/menu_test.gd"))
		runner.name = "MenuTestRunner"
		runner.process_mode = Node.PROCESS_MODE_ALWAYS
		get_tree().root.add_child.call_deferred(runner)
		get_tree().change_scene_to_file.call_deferred(LEVEL)
		return
	_run.call_deferred()


func _check(cond: bool, msg: String) -> void:
	print(("OK   " if cond else "FAIL ") + msg)
	if not cond:
		failures += 1


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _level() -> Node:
	var s := get_tree().current_scene
	return s if s != null and s.find_child("Player", false, false) != null else null


func _load(mode: String) -> Node:
	DayNight.start_mode = mode
	get_tree().reload_current_scene()
	await _frames(3)
	while _level() == null:
		await get_tree().process_frame
	await _frames(5)
	return _level()


func _run() -> void:
	while _level() == null:
		await get_tree().process_frame
	await _frames(5)

	# Пауза и продолжение
	var menu := Game.menu
	menu.open()
	_check(get_tree().paused and menu.is_open(), "меню открыто, игра на паузе")
	var clock := _level().find_child("DayNight", false, false) as DayNight
	var t0 := clock.time
	await _frames(20)
	_check(is_equal_approx(clock.time, t0), "на паузе часы стоят")
	menu.close()
	_check(not get_tree().paused and not menu.is_open(), "«Продолжить» снимает паузу")

	# Начать заново
	Game.add_score(1234)
	Game.combo_add("Проба", 100.0)
	var old_player := _level().find_child("Player", false, false)
	menu.open()
	menu.restart()
	await _frames(3)
	while _level() == null:
		await get_tree().process_frame
	await _frames(5)
	var new_player := _level().find_child("Player", false, false)
	_check(not is_instance_valid(old_player) and new_player != null, "«Начать заново»: уровень построен с нуля")
	_check(Game.total_score == 0 and not Game.has_combo() and not get_tree().paused and Engine.time_scale == 1.0,
		"счёт и комбо обнулены, паузы нет")

	# Днём людей меньше, ночью больше
	var lvl := await _load("day")
	var life := lvl.find_child("CityLife", false, false) as CityLife
	var by_day := life.people_out()
	_check(not (lvl.find_child("DayNight", false, false) as DayNight).is_night(), "старт днём")
	var market := lvl.find_child("FishMarket", false, false) as FishMarket
	_check(market.open and market._fish.visible and not market._covers.visible and market._people[0].visible, "днём рынок работает")
	lvl = await _load("night")
	life = lvl.find_child("CityLife", false, false) as CityLife
	var by_night := life.people_out()
	_check((lvl.find_child("DayNight", false, false) as DayNight).is_night() and Game.night_bonus > 1.0, "старт ночью")
	_check(by_night > by_day * 1.2, "днём на улицах %d человек, ночью %d" % [by_day, by_night])
	market = lvl.find_child("FishMarket", false, false) as FishMarket
	_check(not market.open and not market._fish.visible and market._covers.visible and not market._people[0].visible,
		"ночью рынок закрыт: рыбы нет, прилавки накрыты, торговцев нет")

	# Утро: вечерние люди расходятся (игрока уводим подальше, чтобы не ждали, пока отвернётся)
	clock = lvl.find_child("DayNight", false, false) as DayNight
	(lvl.find_child("Player", false, false) as Node3D).global_position = Vector3(0, 300, 0)
	clock.set_time(5.0)
	await _frames(120)
	var after_dawn := life.people_out()
	_check(after_dawn < by_night * 0.9, "утром люди разошлись: осталось %d" % after_dawn)
	_check(market.open and market._fish.visible, "утром рынок открылся")
	clock.set_time(DayNight.PHASE + 5.0)
	await _frames(120)
	_check(not market.open and not market._people[0].visible, "вечером рынок закрылся")
	_check(life.people_out() > after_dawn * 1.2, "вечером на улицах снова больше людей: %d" % life.people_out())

	# Случайный старт: за несколько запусков бывает и день, и ночь
	var seen := {}
	for i in 8:
		lvl = await _load("")
		seen[(lvl.find_child("DayNight", false, false) as DayNight).is_night()] = true
		if seen.size() == 2:
			break
	_check(seen.size() == 2, "случайный старт даёт и день, и ночь")

	print("ИТОГ: %s" % ("всё прошло" if failures == 0 else "%d провалов" % failures))
	get_tree().quit(failures)
