class_name RitualModule
extends Module
## 祭塔献祭与铜管自动修复。
##
## 击杀按 corpseChance 留下尸体；献祭消耗 1 具尸体，按 data/config/ritual.json
## 的权重抽奖励（诡石 / 物品 / 蓝图）。诡石走 economy.add，物品与蓝图走 items.grant。
## 铜管（defId=copper_pipe）通过 building.placed / building.removed 统计；
## 有铜管时按 copperPipeRepairInterval 定时把损坏的诡火免费修好。
##
## 对外服务：Services.RITUAL —— corpses / sacrifice / copper_pipe_count
## 订阅事件：monster.killed / building.placed / building.removed
## 发出事件：ritual.sacrificed / ritual.repaired

var _corpses: int = 0
## 仍存在的铜管建筑 id 集合（铜管定义来自配置）。
var _copper_pipes: Dictionary = {}
var _cfg: Dictionary = {}
var _repair_timer: float = 0.0


func _init() -> void:
	module_name = Services.RITUAL


func setup(game: Object) -> void:
	super.setup(game)
	game.register_service(Services.RITUAL, self)
	_cfg = game.data().call("cfg", "ritual")
	_corpses = 0
	_copper_pipes.clear()
	_repair_timer = 0.0
	game.bus().call("on", Events.MONSTER_KILLED, _on_monster_killed)
	game.bus().call("on", Events.BUILDING_PLACED, _on_building_placed)
	game.bus().call("on", Events.BUILDING_REMOVED, _on_building_removed)


func tick(dt: float) -> void:
	if _copper_pipes.is_empty():
		_repair_timer = 0.0
		return
	var interval := float(_cfg.get("copperPipeRepairInterval", 15.0))
	if interval <= 0.0:
		return
	_repair_timer += dt
	if _repair_timer < interval:
		return
	_repair_timer -= interval
	_auto_repair_damaged_fires()


# ---------- 对外服务 ----------

func corpses() -> int:
	return _corpses


func copper_pipe_count() -> int:
	return _copper_pipes.size()


## 消耗一具尸体抽奖励。尸体不足返回空字典且不发事件。
func sacrifice() -> Dictionary:
	if _corpses <= 0:
		return {}
	_corpses -= 1
	var kind := _roll_kind()
	var reward := ""
	var amount: float = 1.0
	match kind:
		"guishi":
			reward = "guishi"
			amount = float(_roll_amount())
			var eco: Object = game.call("service", Services.ECONOMY)
			if eco != null:
				eco.call("add", amount)
		"item", "blueprint":
			var pool_field := "itemPool" if kind == "item" else "blueprintPool"
			reward = _pick_from_pool(pool_field)
			amount = 1.0
			var items: Object = game.call("service", Services.ITEMS)
			if items != null and not reward.is_empty():
				items.call("grant", reward)
		_:
			kind = "guishi"
			reward = "guishi"
			amount = 0.0
	var payload := {"kind": kind, "reward": reward, "amount": amount}
	game.bus().call("emit", Events.RITUAL_SACRIFICED, payload)
	return payload


# ---------- 事件订阅 ----------

func _on_monster_killed(_payload: Dictionary) -> void:
	var chance := float(_cfg.get("corpseChance", 1.0))
	if chance <= 0.0 or game.rng.next() >= chance:
		return
	_corpses += 1


func _on_building_placed(payload: Dictionary) -> void:
	var id := str(payload.get("id", ""))
	if id.is_empty():
		return
	if str(payload.get("defId", "")) != str(_cfg.get("copperPipeDefId", "copper_pipe")):
		return
	_copper_pipes[id] = true


func _on_building_removed(payload: Dictionary) -> void:
	_copper_pipes.erase(str(payload.get("id", "")))


# ---------- 内部 ----------

## 按 rewards 权重用 game.rng.next() 抽奖励种类。
func _roll_kind() -> String:
	var rewards: Dictionary = _cfg.get("rewards", {})
	var w_guishi := maxf(0.0, float(rewards.get("guishi", 60.0)))
	var w_item := maxf(0.0, float(rewards.get("item", 25.0)))
	var w_blueprint := maxf(0.0, float(rewards.get("blueprint", 15.0)))
	var total := w_guishi + w_item + w_blueprint
	if total <= 0.0:
		return "guishi"
	var roll: float = float(game.rng.next()) * total
	if roll <= w_guishi:
		return "guishi"
	if roll <= w_guishi + w_item:
		return "item"
	return "blueprint"


## 诡石数量在 [guishiMin, guishiMax] 内。
func _roll_amount() -> int:
	var lo := int(_cfg.get("guishiMin", 2))
	var hi := int(_cfg.get("guishiMax", 6))
	if hi < lo:
		hi = lo
	if hi == lo:
		return lo
	return lo + int(game.rng.next() * float(hi - lo + 1))


func _pick_from_pool(field: String) -> String:
	var pool: Array = _cfg.get(field, [])
	if pool.is_empty():
		return ""
	var idx := int(game.rng.next() * float(pool.size()))
	idx = clampi(idx, 0, pool.size() - 1)
	return str(pool[idx])


## 有铜管时到期的修复：只处理仍损坏的火，修好才发事件。
func _auto_repair_damaged_fires() -> void:
	var fire: Object = game.call("service", Services.FIRE)
	if fire == null:
		return
	var ids: Array = fire.call("fire_ids")
	for id in ids:
		var fire_id := str(id)
		if not bool(fire.call("is_damaged", fire_id)):
			continue
		if bool(fire.call("auto_repair", fire_id)):
			game.bus().call("emit", Events.RITUAL_REPAIRED, {"fireId": fire_id})
