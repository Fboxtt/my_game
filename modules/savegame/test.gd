extends "res://tests/testkit.gd"
## 存档模块自测：多槽位、自动存档、版本迁移、损坏检测、校验和。

const SaveGameModule = preload("res://modules/savegame/savegame.gd")

func _run() -> void:
	_test_slots_and_save()
	_test_meta()
	_test_auto_save()
	_test_corrupt()
	_test_version_migration()


func _game() -> Object:
	var cfg: Dictionary = {
		"version": 2, "dir": "user://saves_test", "manualSlots": 3,
		"autoSlot": "auto", "autoSaveOnDay": true, "checksum": true, "memoryMode": true,
	}
	return make_game([SaveGameModule.new()], {}, 1, {"savegame": cfg})


func _svc(game: Object) -> Object:
	return game.call("service", Services.SAVEGAME)


func _test_slots_and_save() -> void:
	print("=== 存档：多槽位与往返 ===")
	var game := _game()
	var sg := _svc(game)
	check(sg != null, "savegame 服务已注册")
	var slots: Array[String] = sg.call("slot_ids")
	check(slots.size() == 4, "3 手动槽 + 1 自动槽")
	check(slots.has("auto") and slots.has("slot1") and slots.has("slot3"), "槽位名齐全")
	check(not bool(sg.call("has", "slot1")), "开局没有存档")
	check(bool(sg.call("save", "slot1")), "存到 slot1 成功")
	check(bool(sg.call("has", "slot1")), "slot1 存在")
	check(not bool(sg.call("load", "slot2")), "空槽读档失败")
	var store: Dictionary = sg.get("_mem_store")
	var d: Dictionary = JSON.parse_string(str(store.get("slot1", "")))
	check(bool(sg.call("load", "slot1")), "读 slot1 成功")
	check(bool(sg.call("delete", "slot1")), "删除成功")
	check(not bool(sg.call("has", "slot1")), "删除后不存在")


func _test_meta() -> void:
	print("=== 存档：槽位摘要 ===")
	var game := _game()
	var sg := _svc(game)
	sg.call("save", "slot2")
	var meta: Dictionary = sg.call("meta_of", "slot2")
	check(meta.has("day") and meta.has("guishi") and meta.has("kills"), "摘要字段齐全")
	check(int(meta.get("day", 0)) >= 1, "摘要带天数")
	var list: Array[Dictionary] = sg.call("list_slots")
	check(list.size() == 4, "列出 4 个槽")
	var found := false
	for row: Dictionary in list:
		if str(row.get("slot", "")) == "slot2" and bool(row.get("exists", false)):
			found = true
	check(found, "列表标记 slot2 已有存档")


func _test_auto_save() -> void:
	print("=== 存档：天亮自动存档 ===")
	var game := _game()
	var sg := _svc(game)
	check(not bool(sg.call("has", "auto")), "开局无自动档")
	(game.get("clock") as Clock).day = 2
	bus().call("emit", Events.DAY_STARTED, {"day": 2})
	check(bool(sg.call("has", "auto")), "天亮自动写入 auto 槽")
	var meta: Dictionary = sg.call("meta_of", "auto")
	check(int(meta.get("day", 0)) == 2, "自动档记录第 2 天")


func _test_corrupt() -> void:
	print("=== 存档：损坏检测 ===")
	var game := _game()
	var sg := _svc(game)
	sg.call("save", "slot1")
	# 找到内存里的存档文本，改坏它
	var store: Dictionary = sg.get("_mem_store")
	store["slot1"] = "{not json"
	check(not bool(sg.call("is_valid", "slot1")), "坏 JSON 判为无效")
	check(not bool(sg.call("load", "slot1")), "坏档读档失败不崩")
	# 篡改校验和
	sg.call("save", "slot3")
	var raw := str(store["slot3"])
	var parsed: Variant = JSON.parse_string(raw)
	var d: Dictionary = parsed
	d["state"]["clock"]["day"] = 999
	store["slot3"] = JSON.stringify(d)
	check(not bool(sg.call("load", "slot3")), "校验和不符拒绝读档")


func _test_version_migration() -> void:
	print("=== 存档：版本迁移与未来版本 ===")
	var game := _game()
	var sg := _svc(game)
	# 未来版本不读
	var store: Dictionary = sg.get("_mem_store")
	store["slot1"] = JSON.stringify({"version": 99, "state": {}})
	check(not bool(sg.call("load", "slot1")), "未来版本拒绝读档")
	# v1 存档能迁移读取
	var text := "{\"version\":1,\"state\":{\"clock\":{\"day\":3,\"progress\":0.0},\"modules\":{}}}"
	store["slot2"] = text
	check(bool(sg.call("load", "slot2")), "v1 存档迁移后可读")
	var clock: Clock = game.get("clock")
	check(int(clock.day) == 3, "迁移后天数正确恢复")
