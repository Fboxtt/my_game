class_name BuildingForms
extends RefCounted
## 建筑升级形态映射（WP-17 / BD-02~15）。
##
## 数据层的 defId 只有一份（如 `fire`），等级走 `levels[]` 派生；
## 但外观模型是独立资产（`building_fire_lv2` / `_lv3`）。
## 这里只做「defId + level -> assetId」的纯表现层映射：
##   - 没有对应 GLB 的形态回落到 1 级模型，不报错
##   - 箭塔 4~6 级（arrow_fort/cannon_tower/eye_tower）暂未接等级数据，也回落

const FORMS: Dictionary = {
	"fire": {
		1: "building_fire",
		2: "building_fire_lv2",
		3: "building_fire_lv3",
	},
	"arrow_tower": {
		1: "building_arrow_tower",
		2: "building_arrow_tower_lv2",
		3: "building_arrow_tower_lv3",
	},
	"farm": {
		1: "building_farm",
		2: "building_farm_stage2",
		3: "building_farm_stage3",
	},
	"house": {
		1: "building_house",
		2: "building_house_lv2",
		3: "building_house_lv3",
	},
	"wall": {
		1: "building_wall",
		2: "building_wall_lv2",
	},
	"wall_corner": {
		1: "building_wall_corner",
		2: "building_wall_lv2_corner",
	},
	"wall_gate": {
		1: "building_wall_gate",
		2: "building_wall_lv2_gate",
	},
}


## 某 defId + 等级对应的模型资产 ID；无映射时返回 1 级模型。
static func asset_id_for(def_id: String, level: int) -> String:
	var table: Dictionary = FORMS.get(def_id, {})
	if table.is_empty():
		return "building_" + def_id
	return str(table.get(level, table.get(1, "building_" + def_id)))


## 该等级是否换了模型（用于避免无意义的重建）。
static func changes_model(def_id: String, old_level: int, new_level: int) -> bool:
	var old_id := asset_id_for(def_id, old_level)
	var new_id := asset_id_for(def_id, new_level)
	return old_id != new_id and ProxyFactory.has_asset(new_id)
