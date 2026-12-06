extends "res://tests/testkit.gd"
## 数值模拟：3 座 1 级箭塔 vs 1 座 3 级箭塔（都配 1 级诡火，同一夜、同一种子）。
##
## 运行：godot --headless --path . --script res://tools/sim_towers.gd
## 两案都自动续命（燃料 < 10 时花 1 诡石 +10），比较击杀数与净诡石。

const STEPS := 1800  # 10 Hz × 180 秒，跨过整夜


func _run() -> void:
	print("=== 方案 A：1 级火 + 3 座 1 级箭塔（造价 30） ===")
	var a := _simulate(false)
	_print_result(a)

	print("=== 方案 B：1 级火 + 1 座 3 级箭塔（造价 80） ===")
	var b := _simulate(true)
	_print_result(b)

	print("")
	print("结论：A 击杀 %d / 净诡石 %.1f，B 击杀 %d / 净诡石 %.1f" % [
		int(a["kills"]), float(a["net"]), int(b["kills"]), float(b["net"]),
	])


func _simulate(one_big_tower: bool) -> Dictionary:
	var game := make_game(ModuleLoader.instantiate_all(), {}, 20261206)
	var eco: Object = game.call("service", Services.ECONOMY)
	var build: Object = game.call("service", Services.BUILD)
	var player: Object = game.call("service", Services.PLAYER)
	eco.call("add", 100.0)  # 给足预算，基线在建造完之后记

	var fpos: Variant = SceneBuilder.find_cell(data().call("map", "site37"), "F")
	var pos: Vector3 = fpos
	build.call("place_with_id", "fire_main", "fire", pos, 1, false)
	player.call("place", pos)
	if one_big_tower:
		build.call("place", "arrow_tower", pos + Vector3(3, 0, 0), 3, false)
		eco.call("spend", 80.0)
	else:
		for offset: Vector3 in [Vector3(3, 0, 0), Vector3(-3, 0, 0), Vector3(0, 0, 3)]:
			build.call("place", "arrow_tower", pos + offset, 1, true)

	var base := float(eco.call("get_guishi"))
	var kills: Array = []
	var record := func(payload: Dictionary) -> void:
		kills.append(str(payload.get("id", "")))
	var shots: Array = []
	var shot_record := func(_payload: Dictionary) -> void:
		shots.append(1)
	bus().call("on", Events.MONSTER_KILLED, record)
	bus().call("on", Events.TOWER_FIRED, shot_record)
	var fire: Object = game.call("service", Services.FIRE)

	var refuel_cost := float(data().call("cfg", "build").get("towerRefuelCost", 5.0))
	for i: int in range(STEPS):
		# 自动续命：两案同规则，续命花费计入净收入
		if float(fire.call("fuel_of", "fire_main")) < 10.0 and float(eco.call("get_guishi")) >= 1.0:
			if bool(eco.call("spend", 1.0)):
				fire.call("add_fuel", "fire_main", 10.0)
		# 箭塔打空就补供能，两案同规则，补能花费计入净收入
		for tid: String in build.call("ids"):
			var is_tower := str(build.call("def_of", tid)) == "arrow_tower"
			var empty := float(build.call("ammo_of", tid)) < 1.0
			if is_tower and empty and bool(eco.call("can_afford", refuel_cost)):
				build.call("refuel", tid)
		game.call("step", 0.1)

	var monsters: Object = game.call("service", Services.MONSTERS)
	return {
		"kills": kills.size(),
		"shots": shots.size(),
		"net": float(eco.call("get_guishi")) - base,
		"fire_alive": bool(fire.call("is_alive", "fire_main")),
		"monsters_left": int(monsters.call("count")),
	}


func _print_result(r: Dictionary) -> void:
	print("  击杀 %d 只（箭塔开火 %d 次），净收入 %.1f 诡石，火还亮着：%s，场上剩余诡物：%d" % [
		int(r["kills"]), int(r["shots"]), float(r["net"]), str(r["fire_alive"]), int(r["monsters_left"]),
	])
