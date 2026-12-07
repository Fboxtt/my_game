class_name Events
## 事件登记表（契约层 · 冻结区）
##
## 所有跨模块事件必须在这里登记。事件名是模块之间的约定，
## 载荷字段是契约的一部分——改了会影响所有订阅者。
##
## **只有总控能改这个文件。** 模块需要新事件就写提案（`proposals/`）。
##
## 结构：事件名 -> 字段名数组。校验器按这里检查模块发出的载荷。

## 建筑
const BUILDING_PLACED := "building.placed"
const BUILDING_UPGRADED := "building.upgraded"
const BUILDING_REMOVED := "building.removed"
## 建筑受击（WP-02 冲墙诡 / 地龙）：载荷 id / amount / source
const BUILDING_DAMAGED := "building.damaged"

## 诡火
const FIRE_FUEL_CHANGED := "fire.fuelChanged"
const FIRE_RADIUS_CHANGED := "fire.radiusChanged"
const FIRE_EXTINGUISHED := "fire.extinguished"
## 熄灭的后果：进入损坏态 / 修复完成（P1 敌对熄灭）
const FIRE_DAMAGED := "fire.damaged"
const FIRE_REPAIRED := "fire.repaired"

## 昼夜与天气
const PHASE_CHANGED := "phase.changed"
const DAY_STARTED := "day.started"
const NIGHT_STARTED := "night.started"
const WEATHER_CHANGED := "weather.changed"

## 资源
const RESOURCE_CHANGED := "resource.changed"

## 农田作物
const CROP_READY := "crop.ready"
const CROP_HARVESTED := "crop.harvested"

## 战利品
const LOOT_DROPPED := "loot.dropped"

## 物品与装备
const ITEM_EQUIPPED := "item.equipped"
const ITEM_UNEQUIPPED := "item.unequipped"
const ITEM_CONSUMED := "item.consumed"

## Boss 与天灾
const BOSS_SPAWNED := "boss.spawned"
const BOSS_BOLT := "boss.bolt"
const BOSS_SPLIT := "boss.split"
const PLAYER_CHARMED := "player.charmed"
const WAVE_LANDING := "wave.landing"

## 坊市、NPC、祭塔、任务（完整版阶段）
const MARKET_PURCHASED := "market.purchased"
const MARKET_SOLD := "market.sold"
const ITEM_APPRAISED := "item.appraised"
const NPC_AFFINITY := "npc.affinityChanged"
const NPC_RECRUITED := "npc.recruited"
const RITUAL_SACRIFICED := "ritual.sacrificed"
const RITUAL_REPAIRED := "ritual.repaired"
const QUEST_STARTED := "quest.started"
const QUEST_COMPLETED := "quest.completed"

## 立体防线 / 多站点 / 成长 / 势力（契约 1.11）
const DEFENSE_GRINDER := "defense.grinder"
const SITE_ARRIVED := "site.arrived"
const PROGRESSION_CULTIVATED := "progression.cultivated"
const PROGRESSION_LOOKED_BACK := "progression.lookedBack"
const PROGRESSION_ROLE_LEARNED := "progression.roleLearned"
const FACTION_TRIBUTE_PAID := "faction.tributePaid"
const FACTION_REPUTATION := "faction.reputationChanged"
const FACTION_INTEL := "faction.intelBought"
const FACTION_BOUNTY := "faction.bountyClaimed"

## 成长 / 心智 / 力量（契约 1.12，见 docs/CHARACTER_STATS.md）
const ATTR_CHANGED := "attr.changed"
const LEVEL_UP := "level.up"
const EXP_GAINED := "exp.gained"
const SANITY_CHANGED := "sanity.changed"
const SANITY_THRESHOLD := "sanity.threshold"
const SANITY_BROKEN := "sanity.broken"
const CLASS_CHANGED := "class.changed"
const ELEMENT_APPLIED := "element.applied"
const ELEMENT_REACTED := "element.reacted"
const LAW_UNLOCKED := "law.unlocked"
const REPUTATION_CHANGED := "reputation.changed"
const REPUTATION_TAGGED := "reputation.tagged"
const MORALE_CHANGED := "morale.changed"

## 捕兽夹
const TRAP_THROWN := "trap.thrown"
const TRAP_SPRUNG := "trap.sprung"
const TRAP_REELED := "trap.reeled"
const TRAP_CLEARED := "trap.cleared"
const TRAP_EXPIRED := "trap.expired"

## 建筑防御（箭塔/地刺开火）
const TOWER_FIRED := "tower.fired"

## 升级三选一词条
const PERK_OFFERED := "perk.offered"
const PERK_CHOSEN := "perk.chosen"

## 玩家
const PLAYER_HURT := "player.hurt"
const PLAYER_DIED := "player.died"

## 诡物
const MONSTER_SPAWNED := "monster.spawned"
const MONSTER_KILLED := "monster.killed"
## 诡物离场但不算击杀（天亮撤退、清场）。渲染层据此移除节点。
const MONSTER_REMOVED := "monster.removed"

## 诡潮
const WAVE_STARTED := "wave.started"
const WAVE_ENDED := "wave.ended"

## 游戏流程
const GAME_STARTED := "game.started"
const GAME_OVER := "game.over"

## 视野遮罩（WP-05）：血雾/诡眼等局部遮蔽的出现与消失
const VISION_MASK_ADDED := "vision.maskAdded"
const VISION_MASK_REMOVED := "vision.maskRemoved"

## 地图事件（WP-09）：预警 / 开始 / 选择结算
const MAP_EVENT_WARNED := "mapEvent.warned"
const MAP_EVENT_STARTED := "mapEvent.started"
const MAP_EVENT_RESOLVED := "mapEvent.resolved"

## 画质（WP-06）：档位切换 / 自动降档
const QUALITY_CHANGED := "quality.changed"
const QUALITY_AUTO_DOWNSHIFT := "quality.autoDownshift"

## 人口社交（WP-10）：叛离 / 饱食度告警 / 印象标签 / 领主等级
const NPC_LEFT := "npc.left"
const SATIETY_LOW := "satiety.low"
const TAG_ADDED := "tag.added"
const LORD_LEVEL_CHANGED := "lord.levelChanged"

## 生态与养殖（WP-16）：侵染 / 三条路 / 养殖 / 超凡食物链
const CORRUPTION_CHANGED := "corruption.changed"
const CREATURE_GHOSTIFIED := "creature.ghostified"
const CREATURE_MUTATED := "creature.mutated"
const CREATURE_DIED := "creature.died"
const LIVESTOCK_FED := "livestock.fed"
const LIVESTOCK_BRED := "livestock.bred"
const LIVESTOCK_SLAUGHTERED := "livestock.slaughtered"
const MEAT_EATEN := "meat.eaten"

## 互动（WP-15）：悬停 / 执行 / 反馈 / 拒绝
const INTERACT_HOVER := "interact.hover"
const INTERACT_PERFORMED := "interact.performed"
const INTERACT_REFUSED := "interact.refused"

## 剧情（WP-08）：章节 / 对话 / 进度标记 / 成就
const CHAPTER_STARTED := "chapter.started"
const CHAPTER_COMPLETED := "chapter.completed"
const DIALOG_STARTED := "dialog.started"
const DIALOG_ENDED := "dialog.ended"
const FLAG_CHANGED := "flag.changed"
const ACHIEVEMENT_UNLOCKED := "achievement.unlocked"


## 事件名 -> 载荷字段名数组。校验器据此检查。
const DEFS: Dictionary = {
	BUILDING_PLACED: ["id", "defId", "pos", "level"],
	BUILDING_UPGRADED: ["id", "defId", "level"],
	BUILDING_REMOVED: ["id"],
	BUILDING_DAMAGED: ["id", "amount", "source"],
	TOWER_FIRED: ["id", "defId", "pos", "targetId"],
	PERK_OFFERED: ["buildingId", "options"],
	PERK_CHOSEN: ["buildingId", "perkId", "effects"],
	PLAYER_HURT: ["hp", "maxHp", "amount", "source"],
	PLAYER_DIED: ["reason"],

	FIRE_FUEL_CHANGED: ["fireId", "fuel", "capacity"],
	FIRE_RADIUS_CHANGED: ["fireId", "radius"],
	FIRE_EXTINGUISHED: ["fireId", "reason"],
	FIRE_DAMAGED: ["fireId", "reason"],
	FIRE_REPAIRED: ["fireId", "cost"],

	PHASE_CHANGED: ["phase", "day"],
	DAY_STARTED: ["day"],
	NIGHT_STARTED: ["day"],
	WEATHER_CHANGED: ["kind", "windX", "windZ"],

	RESOURCE_CHANGED: ["key", "value", "delta"],
	CROP_READY: ["buildingId", "cropId"],
	CROP_HARVESTED: ["buildingId", "cropId", "yield"],
	LOOT_DROPPED: ["id", "itemId", "name", "grade", "monsterKind", "pos"],

	ITEM_EQUIPPED: ["itemId", "slot", "ownerId"],
	ITEM_UNEQUIPPED: ["itemId", "slot"],
	ITEM_CONSUMED: ["itemId", "effect"],

	BOSS_SPAWNED: ["id", "kind", "pos", "night"],
	BOSS_BOLT: ["id", "targetId", "pos", "damage"],
	BOSS_SPLIT: ["id", "childIds", "pos"],
	PLAYER_CHARMED: ["duration", "source"],
	WAVE_LANDING: ["pos", "wave"],

	MARKET_PURCHASED: ["itemId", "cost"],
	MARKET_SOLD: ["itemId", "earning"],
	ITEM_APPRAISED: ["itemId", "grade"],
	NPC_AFFINITY: ["npcId", "affinity"],
	NPC_RECRUITED: ["npcId"],
	NPC_LEFT: ["npcId", "reason"],
	SATIETY_LOW: ["npcId", "satiety"],
	TAG_ADDED: ["tag", "scope"],
	LORD_LEVEL_CHANGED: ["level"],

	CORRUPTION_CHANGED: ["pos", "value", "tier"],
	CREATURE_GHOSTIFIED: ["species", "pos", "assetId"],
	CREATURE_MUTATED: ["species", "pos", "assetId"],
	CREATURE_DIED: ["species", "pos"],
	LIVESTOCK_FED: ["penId", "species", "amount"],
	LIVESTOCK_BRED: ["penId", "species", "count"],
	LIVESTOCK_SLAUGHTERED: ["penId", "species", "kind", "sanCost"],
	MEAT_EATEN: ["meatKind", "effect", "affinity"],

	INTERACT_HOVER: ["targetId", "action", "available"],
	INTERACT_PERFORMED: ["targetId", "action", "message"],
	INTERACT_REFUSED: ["targetId", "action", "reason"],
	RITUAL_SACRIFICED: ["kind", "reward", "amount"],
	RITUAL_REPAIRED: ["fireId"],
	QUEST_STARTED: ["questId"],
	QUEST_COMPLETED: ["questId", "reward"],

	DEFENSE_GRINDER: ["id", "pos", "count"],
	SITE_ARRIVED: ["siteId", "name", "day"],
	PROGRESSION_CULTIVATED: ["stat", "value", "cost"],
	PROGRESSION_LOOKED_BACK: ["usesLeft", "hpCost"],
	PROGRESSION_ROLE_LEARNED: ["role"],
	FACTION_TRIBUTE_PAID: ["amount", "day"],
	FACTION_REPUTATION: ["value", "delta"],
	FACTION_INTEL: ["kind", "cost"],
	FACTION_BOUNTY: ["monsterKind", "reward"],

	ATTR_CHANGED: ["who", "attr", "old", "new"],
	LEVEL_UP: ["who", "level", "points"],
	EXP_GAINED: ["who", "amount", "source"],
	SANITY_CHANGED: ["who", "delta", "san", "reason"],
	SANITY_THRESHOLD: ["who", "band", "prev"],
	SANITY_BROKEN: ["who"],
	CLASS_CHANGED: ["who", "class", "slot"],
	ELEMENT_APPLIED: ["target", "element", "stacks"],
	ELEMENT_REACTED: ["target", "a", "b", "reaction"],
	LAW_UNLOCKED: ["who", "law", "sequence"],
	REPUTATION_CHANGED: ["scope", "faction", "delta", "witnessed"],
	REPUTATION_TAGGED: ["scope", "faction", "tag"],
	MORALE_CHANGED: ["group", "delta", "morale"],

	TRAP_THROWN: ["id", "from", "to"],
	TRAP_SPRUNG: ["id", "monsterKind"],
	TRAP_REELED: ["id", "pos"],
	TRAP_CLEARED: ["id", "guishi"],
	TRAP_EXPIRED: ["id", "reason"],

	MONSTER_SPAWNED: ["id", "kind", "pos"],
	MONSTER_KILLED: ["id", "kind", "pos", "guishi"],
	MONSTER_REMOVED: ["id", "reason"],

	WAVE_STARTED: ["wave", "count"],
	WAVE_ENDED: ["wave", "survived"],

	GAME_STARTED: [],
	GAME_OVER: ["reason"],

	VISION_MASK_ADDED: ["id", "center", "radius", "duration"],
	VISION_MASK_REMOVED: ["id"],

	MAP_EVENT_WARNED: ["id", "text", "seconds"],
	MAP_EVENT_STARTED: ["id", "name"],
	MAP_EVENT_RESOLVED: ["id", "choice", "name"],

	QUALITY_CHANGED: ["level", "reason"],
	QUALITY_AUTO_DOWNSHIFT: ["from", "to"],

	CHAPTER_STARTED: ["chapter", "title"],
	CHAPTER_COMPLETED: ["chapter", "stats"],
	DIALOG_STARTED: ["id", "speaker"],
	DIALOG_ENDED: ["id", "choice"],
	FLAG_CHANGED: ["flag", "value"],
	ACHIEVEMENT_UNLOCKED: ["id", "title"],
}


## 事件名是否已登记。
static func is_known(event: String) -> bool:
	return DEFS.has(event)


## 某事件要求的所有字段名。
static func fields_of(event: String) -> Array:
	if not DEFS.has(event):
		return []
	var fields: Array = DEFS[event]
	return fields
