class_name Services
## 服务登记表（契约层 · 冻结区）
##
## 模块之间除了事件，还可以通过"服务"取用对方的能力（同步调用）。
## 服务名必须在这里登记，避免两个模块对同一个名字有不同理解。
##
## **只有总控能改这个文件。** 需要新服务就写提案（`proposals/`）。

## 诡火：安全圈判定、加油、查半径
const FIRE := "fire"

## 经济：诡石账本
const ECONOMY := "economy"

## 捕兽夹：抛夹、拉回、补刀
const TRAP := "trap"

## 建造：放置与升级建筑
const BUILD := "build"

## 诡潮：波次调度
const WAVES := "waves"

## 诡物：生成、移动、灼烧、击杀
const MONSTERS := "monsters"

## 玩家角色：位置、移动与生命
const PLAYER := "player"

## 网格寻路：绕开不可通行格
const NAV := "nav"

## 失败结算：状态与结算数据
const GAMEOVER := "gameover"

## 战利品：击杀掉落、背包与出售
const LOOT := "loot"

## 农田：种植、生长、收获与尸体施肥
const FARM := "farm"

## 天气：晴/雨、风向与战斗倍率
const WEATHER := "weather"

## 物品：背包、装备、使用与属性加成
const ITEMS := "items"

## Boss：诡王状态、存活数量与登场夜数
const BOSS := "boss"

## 坊市：每日货物、买卖、鉴定与声望
const MARKET := "market"

## 站点 NPC：好感、赠礼与招募同伴
const NPC := "npc"

## 祭塔：尸体献祭与铜管自动修复
const RITUAL := "ritual"

## 任务节点：主线目标与奖励
const QUEST := "quest"


## 所有已登记的服务名。校验器据此检查模块取用的服务是否存在。
const ALL: Array[String] = [FIRE, ECONOMY, TRAP, BUILD, WAVES, MONSTERS, PLAYER, NAV, GAMEOVER, LOOT, FARM, WEATHER, ITEMS, BOSS, MARKET, NPC, RITUAL, QUEST]


## 服务名是否已登记。
static func is_known(service_name: String) -> bool:
	return ALL.has(service_name)
