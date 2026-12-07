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

## 立体防线：城墙阻挡寻路、绞肉机范围杀伤、塔楼高度加成
const DEFENSE := "defense"

## 多站点：站点切换、旅行冷却与站点倍率
const SITES := "sites"

## 成长：修行吸收、守夜人向后看、职能学习
const PROGRESSION := "progression"

## 势力：家族上缴、声望目击、商会情报与悬赏
const FACTION := "faction"

## 成长：五属性叠加层、经验等级、境界与主副职业（契约 1.12）
const GROWTH := "growth"

## 心智：理智状态、阈值效果与群体士气
const MIND := "mind"

## 力量：五元素亲和/抗性、元素反应与法则序列
const POWER := "power"

## 音频：总线、事件音效映射、3D 定位与 BGM 切换（契约 1.13）
const AUDIO := "audio"

## 存档：多槽位、自动存档、版本迁移与损坏检测（契约 1.13）
const SAVEGAME := "savegame"

## 视野：双燃料照明、遮罩、浓雾与理智缩视野（契约 1.13）
const VISION := "vision"

## 地图事件：随机事件调度、预警与后果链（契约 1.13）
const EVENTS := "events"

## 画质：四档档位、运行时渲染参数、自动降档（契约 1.14）
const QUALITY := "quality"

## 剧情：章节、进度标记、对话、成就（契约 1.15）
const STORY := "story"

## 人口：分组、饱食度、领主等级、评价标签、士气、叛离（契约 1.16）
const POPULATION := "population"

## 生态：侵染度场、三条路判定（契约 1.17）
const ECOLOGY := "ecology"
## 养殖：投喂、繁殖、产出、屠宰、超凡食物链（契约 1.17）
const LIVESTOCK := "livestock"
## 互动：悬停检测、可用性判定、结果反馈、理智联动（契约 1.18）
const INTERACT := "interact"


## 所有已登记的服务名。校验器据此检查模块取用的服务是否存在。
const ALL: Array[String] = [FIRE, ECONOMY, TRAP, BUILD, WAVES, MONSTERS, PLAYER, NAV, GAMEOVER, LOOT, FARM, WEATHER, ITEMS, BOSS, MARKET, NPC, RITUAL, QUEST, DEFENSE, SITES, PROGRESSION, FACTION, GROWTH, MIND, POWER, AUDIO, SAVEGAME, VISION, EVENTS, QUALITY, STORY, POPULATION, ECOLOGY, LIVESTOCK, INTERACT]


## 服务名是否已登记。
static func is_known(service_name: String) -> bool:
	return ALL.has(service_name)
