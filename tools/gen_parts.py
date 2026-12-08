#!/usr/bin/env python3
"""补齐 assets/manifest.json 的 spec.parts 与关键 anims 声明（AN-08 / AS-22）。

背景：manifest 里 221 个资产的 spec.parts 全部为空，逻辑层按名字找不到
弩机 turret / 炮管 barrel / 城门 gate / 风车 blade / 火苗 flame 等运动部件，
导致建筑动画做不了（TASKBOARD_R2 的 P0 缺口）。

本脚本按资产 ID 的语义规则声明部件。部件不要求 GLB 里真有同名节点——
render/anim_view.gd 会按 parts 声明动态挂载/驱动子节点，所以纯数据声明即可。

用法：
    python tools/gen_parts.py --dry-run   # 只看会改哪些
    python tools/gen_parts.py             # 实际写回 manifest
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MANIFEST = ROOT / "assets" / "manifest.json"

# 资产 ID -> 部件声明。每个部件 { node: 节点名, kind: 驱动类型, axis: 旋转轴, speed: 速率 }
# kind: turret(平滑转向) / barrel(后坐) / gate(开合) / blade(旋转) / flame(跳动) / pulse(脉冲)
PARTS: dict[str, list[dict]] = {
    # 诡火：火苗跳动 + 光圈脉冲，燃料不足抖动加剧
    "building_fire": [{"node": "flame", "kind": "flame"}, {"node": "ring", "kind": "pulse"}],
    "building_fire_lv2": [{"node": "flame", "kind": "flame"}, {"node": "ring", "kind": "pulse"}],
    "building_fire_lv3": [{"node": "flame", "kind": "flame"}, {"node": "ring", "kind": "pulse"}],
    # 箭塔：弩机转向 + 射击后坐
    "building_arrow_tower": [{"node": "turret", "kind": "turret", "axis": "y"}, {"node": "barrel", "kind": "barrel"}],
    "building_arrow_tower_lv2": [{"node": "turret", "kind": "turret", "axis": "y"}, {"node": "barrel", "kind": "barrel"}],
    "building_arrow_tower_lv3": [{"node": "turret", "kind": "turret", "axis": "y"}, {"node": "barrel", "kind": "barrel"}],
    "building_arrow_fort": [{"node": "turret", "kind": "turret", "axis": "y"}, {"node": "barrel", "kind": "barrel"}],
    # POLISH-03: 养殖场内塔哨位（batch2/gen_static.py 已有 turret 节点，原表遗漏）
    "building_ranch": [{"node": "turret", "kind": "turret", "axis": "y"}],
    # 炮塔：炮管转向 + 后坐
    "building_cannon_tower": [{"node": "turret", "kind": "turret", "axis": "y"}, {"node": "barrel", "kind": "barrel"}],
    # 风车塔：叶片旋转
    "building_wind_tower": [{"node": "blade", "kind": "blade", "axis": "z", "speed": 1.2}],
    # 城门：开合
    "building_wall_gate": [{"node": "gate", "kind": "gate"}],
    "building_wall_lv2_gate": [{"node": "gate", "kind": "gate"}],
    # POLISH-03: 车辆工坊卷帘门（batch2/gen_static.py 已有 gate 节点，原表遗漏）
    "building_vehicle_workshop": [{"node": "gate", "kind": "gate"}],
    # 祭塔 / 星塔 / 轮回塔：脉冲
    "building_altar_tower": [{"node": "core", "kind": "pulse"}],
    "building_star_tower": [{"node": "core", "kind": "pulse"}],
    "building_reincarnation_tower": [{"node": "core", "kind": "pulse"}],
    # 眼塔：转动的眼球
    "building_eye_tower": [{"node": "eye", "kind": "turret", "axis": "y"}],
}

# 关键建筑补 anims（原本为空，但表现层需要知道能播什么）
ANIMS: dict[str, list[str]] = {
    "building_cannon_tower": ["idle", "attack"],
    "building_arrow_fort": ["idle", "attack"],
    "building_ranch": ["attack", "idle"],  # POLISH-03
    "building_arrow_tower_lv3": ["idle", "attack"],
    "building_wall_gate": ["idle", "open"],
    "building_wall_lv2_gate": ["idle", "open"],
    "building_vehicle_workshop": ["idle", "open"],  # POLISH-03
    "building_wind_tower": ["idle"],
    "building_altar_tower": ["idle", "pulse"],
    "building_star_tower": ["idle", "pulse"],
    "building_reincarnation_tower": ["idle", "pulse"],
    "building_eye_tower": ["idle"],
    "player_survivor": ["idle", "walk", "throw", "pickup", "build"],
}


def main() -> None:
    dry = "--dry-run" in sys.argv
    data = json.loads(MANIFEST.read_text(encoding="utf-8"))
    assets = data["assets"]

    changed_parts = 0
    changed_anims = 0
    for asset_id, parts in PARTS.items():
        if asset_id not in assets:
            print(f"警告：manifest 无 {asset_id}，跳过")
            continue
        spec = assets[asset_id].setdefault("spec", {})
        if spec.get("parts") != parts:
            if not dry:
                spec["parts"] = parts
            changed_parts += 1

    for asset_id, anims in ANIMS.items():
        if asset_id not in assets:
            continue
        spec = assets[asset_id].setdefault("spec", {})
        old = set(spec.get("anims", []))
        if not old.issuperset(anims):
            merged = sorted(old | set(anims))
            if not dry:
                spec["anims"] = merged
            changed_anims += 1

    print(f"{'DRY-RUN ' if dry else ''}改 parts: {changed_parts} 个资产, 补 anims: {changed_anims} 个资产")
    if not dry:
        MANIFEST.write_text(
            json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8"
        )
        print("已写回", MANIFEST)


if __name__ == "__main__":
    main()
