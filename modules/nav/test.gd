extends "res://tests/testkit.gd"
## nav 模块自测：直线、绕行、不可达、起点/终点落在岩石上、边界、确定性。

func _run() -> void:
	var game := make_game([NavModule.new()])
	var nav: Object = game.call("service", Services.NAV)
	check(nav != null, "nav 服务已注册")

	print("=== 寻路：直线可达 ===")
	var p1: Array = nav.call("find_path", Vector3(0, 0, 0), Vector3(0, 0, 4))
	check(p1.size() >= 2, "直线路径非空（%d 点）" % p1.size())
	if p1.size() > 0:
		var first: Vector3 = p1[0]
		check(is_equal_approx(first.x, 0.0) and is_equal_approx(first.z, 0.0), "路径从当前位置开始")
	var last1: Vector3 = p1[p1.size() - 1]
	check(bool(nav.call("is_walkable", last1)), "终点可通行")

	print("=== 寻路：绕开岩石 ===")
	# 第 2 行（z=-11）的 c3/c4 是岩石，从 c2 走到 c5 必须绕
	var p2: Array = nav.call("find_path", Vector3(-11, 0, -11), Vector3(-5, 0, -11))
	check(p2.size() >= 3, "绕行路径多于两点（%d 点）" % p2.size())
	var all_walkable := true
	for p: Vector3 in p2:
		if not bool(nav.call("is_walkable", p)):
			all_walkable = false
	check(all_walkable, "路径上每个点都可通行")

	print("=== 寻路：不可达 ===")
	var p3: Array = nav.call("find_path", Vector3(100, 0, 100), Vector3(-100, 0, -100))
	check(p3.is_empty(), "地图外的起点返回空路径")
	var p4: Array = nav.call("find_path", Vector3(0, 0, 0), Vector3(1000, 0, 1000))
	check(p4.is_empty(), "地图外的终点返回空路径")

	print("=== 寻路：起点在岩石上 ===")
	var p5: Array = nav.call("find_path", Vector3(-9, 0, -11), Vector3(-5, 0, -11))
	check(p5.size() >= 2, "起点在岩石上也能找到路")
	if p5.size() >= 2:
		var second: Vector3 = p5[1]
		check(bool(nav.call("is_walkable", second)), "第二点已经在可通行格")

	print("=== 寻路：终点在岩石上 ===")
	var p6: Array = nav.call("find_path", Vector3(-11, 0, -11), Vector3(-9, 0, -11))
	check(not p6.is_empty(), "终点在岩石上不返回空")
	if not p6.is_empty():
		var end6: Vector3 = p6[p6.size() - 1]
		check(bool(nav.call("is_walkable", end6)), "终点被换成最近的可通行点")

	print("=== 格子换算与边界 ===")
	# 从地图数据推导 F 格，避免地图扩大后测试写死旧坐标
	var rows: Array = data().call("map", "site37").get("rows", [])
	var f_cell := Vector2i(-1, -1)
	for r: int in rows.size():
		var col := str(rows[r]).find("F")
		if col >= 0:
			f_cell = Vector2i(col, r)
			break
	check(f_cell.x >= 0, "地图里有 F 火点")
	var c: Vector2i = nav.call("cell_of", Vector3.ZERO)
	check(c == f_cell, "原点换算成 F 格 %s，实际 %s" % [str(f_cell), str(c)])
	var center: Vector3 = nav.call("center_of", f_cell)
	check(center.is_equal_approx(Vector3.ZERO), "F 格中心在世界原点")
	check(bool(nav.call("is_walkable", Vector3(-13, 0, -13))), "地图内空地可通行")
	check(not bool(nav.call("is_walkable", Vector3(-15, 0, -15))), "地图角落岩石不可通行")
	check(not bool(nav.call("is_walkable", Vector3(100, 0, 0))), "地图外不可通行")

	print("=== 确定性 ===")
	var a: Array = nav.call("find_path", Vector3(-11, 0, -11), Vector3(-5, 0, -11))
	var b: Array = nav.call("find_path", Vector3(-11, 0, -11), Vector3(-5, 0, -11))
	check(a.size() == b.size(), "两次调用路径长度一致")
	var same := true
	for i: int in range(mini(a.size(), b.size())):
		var va: Vector3 = a[i]
		var vb: Vector3 = b[i]
		if not va.is_equal_approx(vb):
			same = false
	check(same, "同输入两次返回相同路径")
