#!/usr/bin/env python3
"""资源台数据采集：扫仓库 -> hub_data.json

用法：
    python tools/hub_build.py            # 写到 tools/hub/data.json
    python tools/hub_build.py --out X    # 指定输出

只读，不改仓库里任何文件。

产出结构：
{
  "meta": { 生成时间、git 提交、仓库根 },
  "assets": [ { id, kind, file, tris, hasBones, bones, anims, size, ... } ],
  "tasks":  [ { id, pack, title, status, deps, assets } ],
  "commits":[ { hash, subject, author, date } ],
  "stats": { 汇总数字 }
}
"""
from __future__ import annotations

import io
import json
import os
import re
import struct
import subprocess
import sys
from datetime import datetime, timezone

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def read_json(path):
    try:
        with io.open(path, encoding="utf-8") as f:
            return json.load(f)
    except Exception:
        return None


def run(cmd):
    try:
        out = subprocess.run(
            cmd, cwd=ROOT, capture_output=True, text=True, timeout=30
        )
        return out.stdout.strip()
    except Exception:
        return ""


# ---------------------------------------------------------------- GLB 解析
def parse_glb(path):
    """从 GLB 头部读出三角面数 / 骨骼数 / 动画名 / 包围盒。不加载几何。"""
    info = {
        "tris": 0,
        "bones": 0,
        "anims": [],
        "meshes": 0,
        "hasBones": False,
        "bbox": None,
        "bytes": 0,
    }
    try:
        with open(path, "rb") as f:
            head = f.read(20)
            if len(head) < 20 or head[:4] != b"glTF":
                return info
            jlen = struct.unpack("<I", head[12:16])[0]
            j = json.loads(f.read(jlen))
    except Exception:
        return info

    info["bytes"] = os.path.getsize(path)
    info["meshes"] = len(j.get("meshes", []))
    acc = j.get("accessors", [])

    # 三角面：每个 primitive 的 indices accessor count / 3
    tris = 0
    lo = [1e9] * 3
    hi = [-1e9] * 3
    for mesh in j.get("meshes", []):
        for prim in mesh.get("primitives", []):
            idx = prim.get("indices")
            if idx is not None and idx < len(acc):
                tris += acc[idx].get("count", 0) // 3
            pos = prim.get("attributes", {}).get("POSITION")
            if pos is not None and pos < len(acc):
                a = acc[pos]
                if "min" in a and "max" in a:
                    for i in range(3):
                        lo[i] = min(lo[i], a["min"][i])
                        hi[i] = max(hi[i], a["max"][i])
    info["tris"] = tris
    if lo[0] < 1e8:
        info["bbox"] = [round(hi[i] - lo[i], 3) for i in range(3)]

    skins = j.get("skins", [])
    if skins:
        info["hasBones"] = True
        info["bones"] = max(len(s.get("joints", [])) for s in skins)
    info["anims"] = [a.get("name", "") for a in j.get("animations", [])]
    return info


# ---------------------------------------------------------------- 源库
# game_source 是资产源文件库：GLB 源、OBJ zip、Blender 生成脚本、缩略图。
# integration 里的 GLB 是产物，没有源文件也没有生成脚本——要改模型只能回源库。
# 缩略图尤其重要：资源台列表靠它，不必逐个实时渲染 3D。
SRC_ROOT = os.environ.get("GAME_SOURCE", r"H:\game_source")

# 源库里「资产 ID -> 目录」的映射规则，按批次推断
SRC_BATCH_DIRS = ("batch1", os.path.join("batch2", "models"),
                  os.path.join("ref_tower", "models"))

# 生成脚本按目录归组（一个目录可能有多个脚本）
SRC_SCRIPT_DIRS = ("batch1", "batch2", "ref_tower",
                   os.path.join("environments", "arrow_tower_procedural"))

# 缩略图目录（相对源库根）
SRC_THUMB_DIRS = (os.path.join("batch1", "thumbs"), os.path.join("batch2", "thumbs"),
                  os.path.join("ref_tower", "thumbs"))


def collect_source_index():
    """扫 game_source，返回 {资产ID: {thumb, glb, scripts, objzip, reproducible}}。

    找不到源库就返回空 dict——资源台照常工作，只是没有缩略图和源文件链接。
    """
    if not os.path.isdir(SRC_ROOT):
        return {}

    index = {}

    def ensure(aid):
        return index.setdefault(aid, {
            "glb": None, "thumb": None, "scripts": [], "objzip": None,
            "reproducible": False, "dir": None,
        })

    # GLB 源文件：文件名即资产 ID（批次目录里没有前缀）
    for rel in SRC_BATCH_DIRS:
        folder = os.path.join(SRC_ROOT, rel)
        if not os.path.isdir(folder):
            continue
        for fn in sorted(os.listdir(folder)):
            if fn.endswith(".glb"):
                aid = fn[:-4]
                rec = ensure(aid)
                rec["glb"] = os.path.join(rel, fn).replace(os.sep, "/")
                rec["dir"] = rel.replace(os.sep, "/")

    # 缩略图：png / jpg 都收，优先 png
    for rel in SRC_THUMB_DIRS:
        folder = os.path.join(SRC_ROOT, rel)
        if not os.path.isdir(folder):
            continue
        for fn in sorted(os.listdir(folder)):
            stem, ext = os.path.splitext(fn)
            if ext.lower() not in (".png", ".jpg", ".jpeg"):
                continue
            # ref_tower 的缩略图带视角后缀（_hero / _front / _top），截掉
            aid = stem
            for suffix in ("_hero", "_front", "_top", "_side", "_back", "_rigged", "_textured"):
                if aid.endswith(suffix):
                    aid = aid[:-len(suffix)]
                    break
            if aid not in index:
                continue
            rec = index[aid]
            # 同资产多视角：优先 _hero，其次 png
            if rec["thumb"] is None or "_hero" in fn or ext.lower() == ".png":
                rec["thumb"] = os.path.join(rel, fn).replace(os.sep, "/")

    # 生成脚本：按目录归组，标为「可复现」
    for rel in SRC_SCRIPT_DIRS:
        folder = os.path.join(SRC_ROOT, rel)
        if not os.path.isdir(folder):
            continue
        scripts = sorted(fn for fn in os.listdir(folder)
                         if fn.endswith(".py") and not fn.startswith("_"))
        if not scripts:
            continue
        for aid, rec in index.items():
            # 脚本作用于整个目录，目录内所有资产都标可复现
            if rec["dir"] and rel.replace(os.sep, "/").startswith(rec["dir"].split("/")[0]):
                rec["scripts"] = [os.path.join(rel, s).replace(os.sep, "/") for s in scripts]
                rec["reproducible"] = True

    # OBJ zip 源文件（文生 3D 资产才有，程序化资产不需要）
    for root, _dirs, files in os.walk(SRC_ROOT):
        if os.sep + ".git" in root or "__pycache__" in root:
            continue
        for fn in files:
            if fn.endswith("_obj.zip"):
                aid = fn[:-len("_obj.zip")]
                if aid in index:
                    index[aid]["objzip"] = os.path.relpath(
                        os.path.join(root, fn), SRC_ROOT).replace(os.sep, "/")

    return index


# ---------------------------------------------------------------- 资产
def collect_assets(src_index=None):
    manifest = read_json(os.path.join(ROOT, "assets", "manifest.json")) or {}
    raw = manifest.get("assets", {})
    src_index = src_index or {}
    out = []
    for aid in sorted(raw.keys()):
        entry = raw[aid]
        if not isinstance(entry, dict):
            continue
        spec = entry.get("spec", {}) or {}
        f = entry.get("file", "")
        rel = f.replace("res://", "") if f.startswith("res://") else f
        full = os.path.join(ROOT, rel.replace("/", os.sep)) if rel else ""

        item = {
            "id": aid,
            "kind": entry.get("kind", "model"),
            "file": rel,
            "exists": bool(full and os.path.isfile(full)),
            "source": entry.get("source"),
            "tris": entry.get("tris"),
            "size": spec.get("size"),
            "anchor": spec.get("anchor"),
            "facing": spec.get("facing"),
            "proxy": spec.get("proxy"),
            "color": spec.get("color"),
            "specAnims": spec.get("anims", []) or [],
            "specParts": spec.get("parts", []) or [],
        }

        # 源库信息：有源 GLB 才算「可回源修改」。
        # 只对带批次前缀（p1_/p2_/ref_）的资产匹配——integration 里无前缀的
        # building_fire / building_arrow_tower 是手工贴图版，与源库 batch2 里
        # 的同名程序化版是不同模型，混配会误导 AI 去改错文件。
        src = None
        if rel and os.path.basename(rel).split("_")[0] in ("p1", "p2", "ref"):
            src = src_index.get(aid)
        if src:
            item["srcGlb"] = src["glb"]
            item["thumb"] = src["thumb"]
            item["srcScripts"] = src["scripts"]
            item["srcObjzip"] = src["objzip"]
            item["reproducible"] = src["reproducible"]

        if item["kind"] == "model" and item["exists"]:
            g = parse_glb(full)
            item["tris"] = g["tris"] or item["tris"]
            item["bones"] = g["bones"]
            item["hasBones"] = g["hasBones"]
            item["anims"] = g["anims"]
            item["bbox"] = g["bbox"]
            item["bytes"] = g["bytes"]
        elif item["kind"] == "model":
            item["bones"] = 0
            item["hasBones"] = False
            item["anims"] = []
            item["bbox"] = None

        out.append(item)
    return out


# ---------------------------------------------------------------- 任务
# 任务表是 Markdown 表格，列不统一，这里做宽松解析。
# TASKBOARD_R2 在「架构规划」副本里，integration 里没有，所以额外找同级目录。
TASK_DOCS = [
    ("MASTER", "docs/MASTER_TASKBOARD.md"),
    ("UI", "docs/UI_TASKBOARD.md"),
    ("R2", "docs/TASKBOARD_R2.md"),
]

# 从标题/描述里猜关联资产，任务 -> 资产双向链接靠它
ASSET_HINT = re.compile(r"`([a-z][a-z0-9_]*(?:_[a-z0-9]+)*)`")


def resolve_doc(rel):
    """先在本仓库找，找不到去同级的「架构规划」副本找。"""
    p = os.path.join(ROOT, rel.replace("/", os.sep))
    if os.path.isfile(p):
        return p
    sibling = os.path.join(os.path.dirname(ROOT), "架构规划", rel.replace("/", os.sep))
    if os.path.isfile(sibling):
        return sibling
    # 退一步：任意同级目录
    parent = os.path.dirname(ROOT)
    if os.path.isdir(parent):
        for name in os.listdir(parent):
            cand = os.path.join(parent, name, rel.replace("/", os.sep))
            if os.path.isfile(cand):
                return cand
    return None


def parse_task_tables():
    """按表头动态对齐列。任务表列不统一（有的有体型列，有的没有），写死位置会错位。"""
    tasks = []
    seen = set()
    for pack, rel in TASK_DOCS:
        path = resolve_doc(rel)
        if not path:
            continue
        with io.open(path, encoding="utf-8") as f:
            lines = f.read().split("\n")

        header = None  # 当前表格的表头列名
        for line in lines:
            raw = line.strip()
            # 其他 AI 用 "✅ M-01 | ... |" 标完成，这类行不以 | 开头，要单独收
            lead = re.match(r"^(✅|🔄|❌|📐|⚠️)\s*", raw)
            if lead and "|" in raw:
                cells = [c.strip() for c in raw[lead.end():].strip().strip("|").split("|")]
                if len(cells) >= 2:
                    _push_task(cells, lead.group(1), header, pack, tasks, seen)
                continue

            if not raw.startswith("|"):
                header = None  # 表格结束
                continue
            cells = [c.strip() for c in raw.strip("|").split("|")]
            if len(cells) < 2:
                continue
            if set("".join(cells)) <= set("-: |"):
                continue  # 分隔行，表头已在上一行设好

            # 表头行：首列不是任务编号就当表头
            first = cells[0].replace("**", "").replace("~~", "").strip()
            if not re.match(r"^([A-Z]{1,3}-\d+|\d+)(?:\s|$)", first):
                header = [c.replace("**", "").strip() for c in cells]
                continue

            _push_task(cells, "", header, pack, tasks, seen)
    return tasks


def _push_task(cells, mark, header, pack, tasks, seen):
    """把一行表格转成任务。mark 是行首状态符号（✅/🔄/❌/📐/⚠️）。"""
    first = cells[0].replace("**", "").replace("~~", "").strip()
    m = re.match(r"^([A-Z]{1,3}-\d+|\d+)(?:\s+(.*))?$", first)
    if not m:
        return
    tid = m.group(1)
    if tid in seen:
        return
    seen.add(tid)

    inline_name = (m.group(2) or "").strip()
    body = cells[1:]

    def col(*names):
        """按表头名取列，取不到返回空。"""
        if not header:
            return ""
        for n in names:
            for i, h in enumerate(header):
                if n in h:
                    # header[0] 是编号列，body 少了它，所以减 1
                    j = i - 1
                    if 0 <= j < len(body):
                        return body[j]
        return ""

    title = inline_name or col("任务", "内容", "系统", "名称") or (body[0] if body else "")
    title = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", title)
    title = title.replace("**", "").replace("~~", "").strip()

    status = {
        "✅": "done", "🔄": "wip", "❌": "todo",
        "📐": "planned", "⚠️": "blocked",
    }.get(mark, "todo")

    tasks.append({
        "id": tid if not tid.isdigit() else f"{pack}-{tid}",
        "pack": pack,
        "title": title,
        "owner": col("节点", "负责人", "归属").replace("`", ""),
        "deps": col("依赖").replace("`", ""),
        "tier": col("体型", "优先级").replace("`", ""),
        "accept": col("验收", "说明", "为什么", "内容").replace("`", ""),
        "status": status,
        "assets": [],
    })


# ---------------------------------------------------------------- git
def collect_commits(limit=200):
    fmt = "%h\t%an\t%ad\t%s"
    out = run(["git", "log", f"-{limit}", f"--pretty=format:{fmt}", "--date=short"])
    commits = []
    for line in out.split("\n"):
        if not line.strip():
            continue
        parts = line.split("\t")
        if len(parts) < 4:
            continue
        commits.append({
            "hash": parts[0],
            "author": parts[1],
            "date": parts[2],
            "subject": parts[3],
        })
    return commits


# ---------------------------------------------------------------- 主流程
def link_tasks_to_assets(tasks, assets):
    """任务 -> 资产。靠三层匹配：精确 id、资产名前缀、任务编号与工作包对应。"""
    ids = {a["id"] for a in assets}
    # 资产 id 的语义前缀，如 monster_monkey_ghost -> monster
    by_prefix = {}
    for aid in ids:
        by_prefix.setdefault(aid.split("_")[0], set()).add(aid)

    for t in tasks:
        blob = " ".join([t["title"], t["accept"], t["deps"], t["owner"]])
        hits = set()
        # 1) 反引号里的精确 id
        for m in ASSET_HINT.finditer(blob):
            if m.group(1) in ids:
                hits.add(m.group(1))
        # 2) 提到某类资产前缀（"怪物模型"、"建筑模型"、"图标"）
        for word, prefix in (
            ("怪物", "monster"), ("诡物", "monster"), ("建筑", "building"),
            ("图标", "icon"), ("光标", "cursor"), ("立绘", "portrait"),
            ("特效", "fx"), ("弹道", "fx"), ("物品", "item"),
            ("地形", "tile"), ("动物", "animal"), ("植物", "plant"),
        ):
            if word in blob and prefix in by_prefix:
                hits |= by_prefix[prefix]
        t["assets"] = sorted(hits)[:40]  # 上限，避免"建筑"这类词把 40 个都拉进来
    return tasks


def main():
    out_path = os.path.join(ROOT, "tools", "hub", "data.json")
    if "--out" in sys.argv:
        out_path = sys.argv[sys.argv.index("--out") + 1]

    src_index = collect_source_index()
    assets = collect_assets(src_index)
    tasks = parse_task_tables()
    commits = collect_commits()
    link_tasks_to_assets(tasks, assets)

    models = [a for a in assets if a["kind"] == "model"]
    stats = {
        "assetsTotal": len(assets),
        "models": len(models),
        "icons": sum(1 for a in assets if a["kind"] == "icon"),
        "cursors": sum(1 for a in assets if a["kind"] == "cursor"),
        "portraits": sum(1 for a in assets if a["kind"] == "portrait"),
        "modelsMissing": sum(1 for a in models if not a["exists"]),
        "modelsWithBones": sum(1 for a in models if a.get("hasBones")),
        "modelsWithAnims": sum(1 for a in models if a.get("anims")),
        "modelsWithSpecParts": sum(1 for a in models if a.get("specParts")),
        "trisTotal": sum(a.get("tris") or 0 for a in models),
        "trisMax": max((a.get("tris") or 0) for a in models) if models else 0,
        "tasksTotal": len(tasks),
        "tasksLinked": sum(1 for t in tasks if t["assets"]),
        "commits": len(commits),
        "modules": len([d for d in os.listdir(os.path.join(ROOT, "modules"))
                        if os.path.isdir(os.path.join(ROOT, "modules", d))]),
        # 源库（game_source）相关
        "srcAvailable": bool(src_index),
        "srcModels": len(src_index),
        "modelsWithThumb": sum(1 for a in models if a.get("thumb")),
        "modelsReproducible": sum(1 for a in models if a.get("reproducible")),
        "modelsWithSrcGlb": sum(1 for a in models if a.get("srcGlb")),
    }

    data = {
        "meta": {
            "generated": datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M:%S UTC"),
            "head": run(["git", "rev-parse", "--short", "HEAD"]),
            "branch": run(["git", "rev-parse", "--abbrev-ref", "HEAD"]),
            "root": ROOT,
        },
        "stats": stats,
        "assets": assets,
        "tasks": tasks,
        "commits": commits,
    }

    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    with io.open(out_path, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=1)

    print(f"写入 {out_path}")
    for k, v in stats.items():
        print(f"  {k}: {v}")


if __name__ == "__main__":
    main()
