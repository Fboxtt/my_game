extends "res://tests/testkit.gd"
## mind 模块自测：理智、阈值效果、疯狂、士气与事件载荷。
## 新脚本的 class_name 可能尚未被 Godot 缓存，所以这里一律用 preload。

const MindModule = preload("res://modules/mind/mind.gd")


class FakeMindPlayer extends RefCounted:
	var safe: bool = true
	var dead: bool = false
	var pos: Vector3 = Vector3.ZERO

	func is_safe() -> bool:
		return safe

	func is_dead() -> bool:
		return dead

	func position() -> Vector3:
		return pos


class FakeMindGrowth extends RefCounted:
	## -1 表示派生值为 0，让 mind 回退到配置默认。
	var max_sanity: float = -1.0
	var attrs: Dictionary = {}
	var calls: Array = []

	func derived_of(_who: String, key: String) -> float:
		if key == "maxSanity" and max_sanity > 0.0:
			return max_sanity
		return 0.0

	func add_attr(who: String, attr: String, delta: float, reason: String = "") -> bool:
		calls.append({"who": who, "attr": attr, "delta": delta, "reason": reason})
		attrs[attr] = float(attrs.get(attr, 0.0)) + delta
		return true


var mind: Object
var player: FakeMindPlayer
var growth: FakeMindGrowth


func _run() -> void:
	_test_initial_and_cap()
	_test_restore_dark_dead()
	_test_bands_and_effects()
	_test_threshold_events()
	_test_break_once_and_reset()
	_test_charm_and_morale()
	_test_tick_throttle()


func _fresh(with_growth: bool = true) -> void:
	player = FakeMindPlayer.new()
	growth = FakeMindGrowth.new()
	mind = MindModule.new()
	if with_growth:
		make_game([mind], {"player": player, "growth": growth})
	else:
		make_game([mind], {"player": player})


func _has_fields(payload: Dictionary, event: String) -> bool:
	for key: String in Events.fields_of(event):
		if not payload.has(key):
			return false
	return true


func _test_initial_and_cap() -> void:
	_fresh()
	check(is_equal_approx(float(mind.call("san", "player")), 100.0), "初始理智满值 100")
	check(is_equal_approx(float(mind.call("san_max", "player")), 100.0), "理智上限默认 100")
	growth.max_sanity = 120.0
	check(is_equal_approx(float(mind.call("san_max", "player")), 120.0), "优先取 growth.derived_of 的上限")
	_fresh(false)
	check(is_equal_approx(float(mind.call("san_max", "player")), 100.0), "无 growth 服务时回退配置默认")
	check(is_equal_approx(float(mind.call("san", "player")), 100.0), "回退默认值后初始理智仍是满值")


func _test_restore_dark_dead() -> void:
	_fresh()
	mind.call("set_san", "player", 50.0, "test")
	check(is_equal_approx(float(mind.call("san", "player")), 50.0), "set_san 直接设置理智")
	mind.call("tick", 1.0)
	check(is_equal_approx(float(mind.call("san", "player")), 52.0), "光圈内 1 秒恢复 2")
	player.safe = false
	mind.call("tick", 1.0)
	check(is_equal_approx(float(mind.call("san", "player")), 50.5), "黑暗中 1 秒扣 1.5")
	player.dead = true
	mind.call("tick", 1.0)
	check(is_equal_approx(float(mind.call("san", "player")), 50.5), "玩家死亡时 tick 不处理")
	player.dead = false
	mind.call("tick", 0.5)
	check(is_equal_approx(float(mind.call("san", "player")), 49.75), "半秒黑暗扣 0.75 可预测")
	check(not mind.call("drain", "player", 0.0, "noop"), "0 扣减返回 false")
	check(not mind.call("restore_san", "player", 0.0, "noop"), "0 恢复返回 false")


func _test_bands_and_effects() -> void:
	_fresh()
	mind.call("set_san", "player", 100.0, "seed")
	check(str(mind.call("band_of", "player")) == "清醒", "满理智是清醒")
	check(is_equal_approx(float(mind.call("vision_mul")), 1.0), "清醒视野不减")
	check(not bool(mind.call("is_phantom_active")), "清醒没有幻觉")
	mind.call("set_san", "player", 60.0, "seed")
	check(str(mind.call("band_of", "player")) == "动摇", "60% 是动摇")
	check(is_equal_approx(float(mind.call("vision_mul")), 0.8), "动摇视野 -20%")
	check(is_equal_approx(float(mind.call("perception_mul")), 0.7), "动摇感知 -30%")
	check(not bool(mind.call("is_chaos")), "动摇不失控")
	mind.call("set_san", "player", 30.0, "seed")
	check(str(mind.call("band_of", "player")) == "幻觉", "30% 是幻觉")
	check(bool(mind.call("is_phantom_active")), "幻觉出现假诡物")
	check(not bool(mind.call("is_chaos")), "幻觉还不会乱跑")
	mind.call("set_san", "player", 10.0, "seed")
	check(str(mind.call("band_of", "player")) == "恐慌", "10% 是恐慌")
	check(bool(mind.call("is_chaos")), "恐慌角色乱跑")
	check(is_equal_approx(float(mind.call("build_fail_chance")), 0.3), "恐慌建造失败率 +30%")
	mind.call("set_san", "player", 0.0, "seed")
	check(str(mind.call("band_of", "player")) == "疯狂", "归零是疯狂")
	check(is_equal_approx(float(mind.call("vision_mul")), 0.6), "疯狂视野进一步下降")


func _test_threshold_events() -> void:
	_fresh()
	var changes: Array = []
	var thresholds: Array = []
	bus().call("on", Events.SANITY_CHANGED, func(p: Dictionary) -> void: changes.append(p))
	bus().call("on", Events.SANITY_THRESHOLD, func(p: Dictionary) -> void: thresholds.append(p))
	mind.call("set_san", "player", 60.0, "dark")
	check(changes.size() == 1, "理智变化发出 sanity.changed")
	check(_has_fields(changes[0], Events.SANITY_CHANGED), "sanity.changed 载荷字段齐全")
	check(is_equal_approx(float(changes[0].get("delta", 0.0)), -40.0), "增量正确")
	check(is_equal_approx(float(changes[0].get("san", 0.0)), 60.0), "当前理智正确")
	check(str(changes[0].get("reason", "")) == "dark", "reason 必填且透传")
	check(thresholds.size() == 1, "跨越阈值发出 sanity.threshold")
	check(_has_fields(thresholds[0], Events.SANITY_THRESHOLD), "sanity.threshold 载荷字段齐全")
	check(str(thresholds[0].get("band", "")) == "动摇" and str(thresholds[0].get("prev", "")) == "清醒", "阈值带新旧档位")
	mind.call("set_san", "player", 60.0, "repeat")
	check(changes.size() == 1, "无变化不重复发事件")


func _test_break_once_and_reset() -> void:
	_fresh()
	var broken: Array = []
	bus().call("on", Events.SANITY_BROKEN, func(p: Dictionary) -> void: broken.append(p))
	mind.call("drain", "player", 100.0, "mad_test")
	check(is_equal_approx(float(mind.call("san", "player")), 0.0), "理智被扣到 0")
	check(broken.size() == 1, "归零发出一次 sanity.broken")
	check(_has_fields(broken[0], Events.SANITY_BROKEN) and str(broken[0].get("who", "")) == "player", "sanity.broken 载荷带 who")
	check(growth.calls.size() == 1, "疯狂调用 growth.add_attr 一次")
	check(str(growth.calls[0].get("attr", "")) == "spi" and is_equal_approx(float(growth.calls[0].get("delta", 0.0)), -5.0), "永久扣 5 点精神")
	check(str(growth.calls[0].get("reason", "")) == "madness", "扣精神带 madness 原因")
	check(not bool(mind.call("drain", "player", 5.0, "dark")), "0 理智继续扣不产生变化")
	check(broken.size() == 1, "重复归零不重复触发疯狂")
	mind.call("restore", "player", 19.0, "fire")
	mind.call("drain", "player", 19.0, "dark")
	check(broken.size() == 1, "未恢复到 resetAfterBreak 不会重置疯狂")
	mind.call("restore", "player", 20.0, "fire")
	mind.call("drain", "player", 20.0, "dark")
	check(broken.size() == 2, "恢复到 20 以上后可再次触发疯狂")
	check(is_equal_approx(float(growth.attrs.get("spi", 0.0)), -10.0), "两次疯狂累计扣 10 点精神")


func _test_charm_and_morale() -> void:
	_fresh()
	mind.call("set_san", "player", 80.0, "seed")
	var morale_events: Array = []
	bus().call("on", Events.MORALE_CHANGED, func(p: Dictionary) -> void: morale_events.append(p))
	bus().call("emit", Events.PLAYER_CHARMED, {"duration": 2.0, "source": "boss"})
	check(is_equal_approx(float(mind.call("san", "player")), 75.0), "魅惑扣 5 理智")
	check(is_equal_approx(float(mind.call("morale", "site")), 50.0), "士气默认 50")
	bus().call("emit", Events.MONSTER_KILLED, {"id": "m1", "kind": "monkey_ghost", "pos": Vector3.ZERO, "guishi": 1.0})
	check(is_equal_approx(float(mind.call("morale", "site")), 51.0), "击杀士气 +1")
	bus().call("emit", Events.PLAYER_HURT, {"hp": 18.0, "maxHp": 20.0, "amount": 2.0, "source": "test"})
	check(is_equal_approx(float(mind.call("morale", "site")), 49.0), "玩家受伤士气 -2")
	check(morale_events.size() == 2, "士气变化发出两次事件")
	check(_has_fields(morale_events[0], Events.MORALE_CHANGED), "morale.changed 载荷字段齐全")
	check(str(morale_events[0].get("group", "")) == "site" and is_equal_approx(float(morale_events[0].get("delta", 0.0)), 1.0), "士气事件带分组与增量")
	mind.call("add_morale", "site", 32.0)
	check(is_equal_approx(float(mind.call("morale_mul", "site")), 1.1), "士气 >80 倍率 1.1")
	mind.call("add_morale", "site", -43.0)
	check(is_equal_approx(float(mind.call("morale_mul", "site")), 0.8), "士气 <40 倍率 0.8")
	mind.call("add_morale", "site", 12.0)
	check(is_equal_approx(float(mind.call("morale_mul", "site")), 1.0), "中等士气倍率 1.0")
	mind.call("add_morale", "site", 0.0)
	check(morale_events.size() == 5, "0 士气变化不发事件")


func _test_tick_throttle() -> void:
	_fresh()
	mind.call("set_san", "player", 50.0, "seed")
	var changes: Array = []
	bus().call("on", Events.SANITY_CHANGED, func(p: Dictionary) -> void: changes.append(p))
	player.safe = false
	mind.call("tick", 1.0)
	check(changes.size() == 6, "黑暗每秒按 0.25 粒度发 6 次变化")
	check(is_equal_approx(float(mind.call("san", "player")), 48.5), "黑暗 1 秒净扣 1.5")
	check(str(changes[0].get("reason", "")) == "dark", "黑暗变化原因 dark")
	player.safe = true
	mind.call("tick", 1.0)
	check(changes.size() == 14, "光圈内每秒按 0.25 粒度发 8 次变化")
	check(is_equal_approx(float(mind.call("san", "player")), 50.5), "光圈内 1 秒净恢复 2")
	check(str(changes[6].get("reason", "")) == "fire", "恢复变化原因 fire")
