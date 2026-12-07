#!/usr/bin/env python3
"""AS-21：修正 manifest.json 里错误的近黑 spec.color。

根因：旧版 register_assets.py 把 glTF 的线性 baseColorFactor 当 sRGB 又转了一次，
导致本应是 #8a3b3b 的颜色变成 #0d0101，占位代理模型显示成纯黑方块。

本脚本用正确的线性→sRGB 公式，从每个 GLB 的真实 baseColorFactor 重算 color，
只更新「明显错误」（近黑）的条目，不动已经正确的颜色。

用法：
    python tools/fix_colors.py --dry-run
    python tools/fix_colors.py
"""
from __future__ import annotations

import json
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MANIFEST = ROOT / "assets" / "manifest.json"


def srgb_to_byte(c: float) -> int:
    if c <= 0.0031308:
        c = c * 12.92
    else:
        c = 1.055 * (c ** (1 / 2.4)) - 0.055
    return max(0, min(255, round(c * 255)))


def color_of_glb(path: Path) -> str | None:
    try:
        data = path.read_bytes()
        n = struct.unpack_from("<I", data, 12)[0]
        doc = json.loads(data[20:20 + n])
        mats = doc.get("materials", [])
        if not mats:
            return None
        fac = mats[0].get("pbrMetallicRoughness", {}).get("baseColorFactor")
        if not fac or len(fac) < 3:
            return None
        return "#%02x%02x%02x" % tuple(srgb_to_byte(fac[k]) for k in range(3))
    except (OSError, ValueError, struct.error, IndexError):
        return None


def is_near_black(color: str) -> bool:
    if not color.startswith("#") or len(color) < 7:
        return False
    try:
        r, g, b = int(color[1:3], 16), int(color[3:5], 16), int(color[5:7], 16)
    except ValueError:
        return False
    return max(r, g, b) < 0x20


def main() -> None:
    dry = "--dry-run" in sys.argv
    data = json.loads(MANIFEST.read_text(encoding="utf-8"))
    assets = data["assets"]
    fixed: list[tuple[str, str, str]] = []
    skipped = 0
    for asset_id, entry in assets.items():
        spec = entry.get("spec", {})
        old = str(spec.get("color", ""))
        if not is_near_black(old):
            continue
        rel = str(entry.get("file", "")).replace("res://", "")
        path = ROOT / rel
        if not path.exists():
            skipped += 1
            continue
        new = color_of_glb(path)
        if new and not is_near_black(new) and new != old:
            fixed.append((asset_id, old, new))
            if not dry:
                spec["color"] = new

    prefix = "DRY-RUN " if dry else ""
    print(f"{prefix}可修正近黑 color: {len(fixed)} 个（跳过无 GLB: {skipped}）")
    for asset_id, old, new in fixed[:25]:
        print(f"  {asset_id:32s} {old} -> {new}")
    if len(fixed) > 25:
        print(f"  ... 还有 {len(fixed) - 25} 个")
    if not dry:
        MANIFEST.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        print("已写回", MANIFEST)


if __name__ == "__main__":
    main()
