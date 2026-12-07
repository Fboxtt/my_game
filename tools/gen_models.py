#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
WP-04 程序化 GLB 生成器（纯 Python 标准库，无第三方依赖）。

补齐 ART_ASSET_LIST.md 标记「待做」但 manifest 尚未登记的资产：
  - item_*  物品与掉落物（地上必须看得见）
  - fx_*    元素/理智/血雾特效（自发光 `_emit` 材质）
  - tile_*  地形场景件（树、天然火、血池）

设计约束（docs/ART_ASSET_LIST.md 硬规则）：
  - 原点在底面中心，朝向 +X，尺寸与 spec.size 一致
  - 自发光部件用独立材质（名字带 `_emit`）
  - 面数远低于手机 100K 红线
  - 模型脚底在 y=0，向上延伸（scene_builder 的 _tile_base_y 依赖此约定）

生成的 GLB 是合法 glTF 2.0：scene/nodes/meshes/materials/accessors/bufferViews/buffers。
重复运行会覆盖同名 GLB（确定性输出，随机种子固定）。

用法：
    python tools/gen_models.py            # 生成 GLB + 合并进 assets/manifest.json
    python tools/gen_models.py --dry-run  # 只打印将生成的资产，不写文件
"""

import sys
import json
import math
import struct
import hashlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MODELS = ROOT / "assets" / "models"
MANIFEST = ROOT / "assets" / "manifest.json"
PREFIX = "p3"  # 第三批：程序化补齐（p1=第一批代理，p2=第二批建筑/特效）

# --------------------------------------------------------------------------
# 图元生成：返回 (positions, normals, uvs, indices)
# 所有图元以「局部原点」为中心构建，由 node.translation 摆到脚底之上。
# --------------------------------------------------------------------------


def box(w, h, d):
    x, y, z = w / 2.0, h / 2.0, d / 2.0
    p = [
        (-x, -y, -z), (x, -y, -z), (x, y, -z), (-x, y, -z),
        (-x, -y, z), (x, -y, z), (x, y, z), (-x, y, z),
    ]
    faces = [
        ((0, 0, -1), [0, 1, 2, 3]),
        ((0, 0, 1), [5, 4, 7, 6]),
        ((-1, 0, 0), [4, 0, 3, 7]),
        ((1, 0, 0), [1, 5, 6, 2]),
        ((0, -1, 0), [4, 5, 1, 0]),
        ((0, 1, 0), [3, 2, 6, 7]),
    ]
    pos, nor, uv, idx = [], [], [], []
    for n, quad in faces:
        base = len(pos)
        for vi in quad:
            pos.append(p[vi])
            nor.append(n)
        uv.extend([(0, 0), (1, 0), (1, 1), (0, 1)])
        idx.extend([base, base + 1, base + 2, base, base + 2, base + 3])
    return pos, nor, uv, idx


def sphere(r, seg=10, rings=6):
    pos, nor, uv, idx = [], [], [], []
    for ring in range(rings + 1):
        v = ring / rings
        phi = v * math.pi
        for s in range(seg + 1):
            u = s / seg
            theta = u * 2.0 * math.pi
            nx = math.sin(phi) * math.cos(theta)
            ny = math.cos(phi)
            nz = math.sin(phi) * math.sin(theta)
            pos.append((nx * r, ny * r, nz * r))
            nor.append((nx, ny, nz))
            uv.append((u, v))
    for ring in range(rings):
        for s in range(seg):
            a = ring * (seg + 1) + s
            b = a + seg + 1
            idx.extend([a, b, a + 1, a + 1, b, b + 1])
    return pos, nor, uv, idx


def cylinder(r, h, seg=10):
    pos, nor, uv, idx = [], [], [], []
    hy = h / 2.0
    for s in range(seg + 1):
        u = s / seg
        t = u * 2.0 * math.pi
        nx, nz = math.cos(t), math.sin(t)
        pos.append((nx * r, -hy, nz * r))
        nor.append((nx, 0, nz))
        uv.append((u, 0))
        pos.append((nx * r, hy, nz * r))
        nor.append((nx, 0, nz))
        uv.append((u, 1))
    for s in range(seg):
        a = s * 2
        idx.extend([a, a + 1, a + 2, a + 2, a + 1, a + 3])
    # 顶盖 / 底盖
    for sign, yy in ((1, hy), (-1, -hy)):
        center = len(pos)
        pos.append((0, yy, 0))
        nor.append((0, sign, 0))
        uv.append((0.5, 0.5))
        for s in range(seg + 1):
            t = (s / seg) * 2.0 * math.pi
            pos.append((math.cos(t) * r, yy, math.sin(t) * r))
            nor.append((0, sign, 0))
            uv.append((math.cos(t) * 0.5 + 0.5, math.sin(t) * 0.5 + 0.5))
        for s in range(seg):
            if sign > 0:
                idx.extend([center, center + 1 + s, center + 2 + s])
            else:
                idx.extend([center, center + 2 + s, center + 1 + s])
    return pos, nor, uv, idx


def cone(r, h, seg=8):
    pos, nor, uv, idx = [], [], [], []
    hy = h / 2.0
    apex = len(pos)
    pos.append((0, hy, 0))
    nor.append((0, 1, 0))
    uv.append((0.5, 1))
    for s in range(seg + 1):
        t = (s / seg) * 2.0 * math.pi
        nx, nz = math.cos(t), math.sin(t)
        pos.append((nx * r, -hy, nz * r))
        nor.append((nx, 0.3, nz))
        uv.append((s / seg, 0))
    for s in range(seg):
        idx.extend([apex, apex + 1 + s, apex + 2 + s])
    center = len(pos)
    pos.append((0, -hy, 0))
    nor.append((0, -1, 0))
    uv.append((0.5, 0.5))
    for s in range(seg + 1):
        t = (s / seg) * 2.0 * math.pi
        pos.append((math.cos(t) * r, -hy, math.sin(t) * r))
        nor.append((0, -1, 0))
        uv.append((math.cos(t) * 0.5 + 0.5, math.sin(t) * 0.5 + 0.5))
    for s in range(seg):
        idx.extend([center, center + 2 + s, center + 1 + s])
    return pos, nor, uv, idx


def quad(w, d):
    x, z = w / 2.0, d / 2.0
    pos = [(-x, 0, -z), (x, 0, -z), (x, 0, z), (-x, 0, z)]
    nor = [(0, 1, 0)] * 4
    uv = [(0, 0), (1, 0), (1, 1), (0, 1)]
    idx = [0, 1, 2, 0, 2, 3]
    return pos, nor, uv, idx


PRIMS = {"box": box, "sphere": sphere, "cylinder": cylinder, "cone": cone, "quad": quad}


# --------------------------------------------------------------------------
# 十六进制颜色 -> glTF baseColorFactor (线性近似，仅做 sRGB->linear 近似)
# --------------------------------------------------------------------------


def hex_color(h):
    h = h.lstrip("#")
    r, g, b = int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)
    def lin(c):
        c = c / 255.0
        return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
    return [lin(r), lin(g), lin(b), 1.0]


# --------------------------------------------------------------------------
# GLB 组装
# --------------------------------------------------------------------------

COMP_FLOAT = 5126
COMP_USHORT = 5123
TARGET_ARRAY = 34962
TARGET_ELEMENT = 34963


def build_glb(parts):
    """parts: list of dict(prim, args, color, emit, metal, rough, trans)"""
    blob = bytearray()
    buffer_views = []
    accessors = []
    meshes = []
    nodes = []
    materials = []

    def add_view(data, target):
        while len(blob) % 4:
            blob.append(0)
        off = len(blob)
        blob.extend(data)
        bv = {"buffer": 0, "byteLength": len(data), "byteOffset": off, "target": target}
        buffer_views.append(bv)
        return len(buffer_views) - 1

    def accessor(view, comp, count, typ, minmax=None):
        a = {"bufferView": view, "componentType": comp, "count": count, "type": typ}
        if minmax:
            a["min"] = minmax[0]
            a["max"] = minmax[1]
        accessors.append(a)
        return len(accessors) - 1

    mat_index = {}

    def material_for(color, emit, metal, rough):
        key = (color, emit, metal, rough)
        if key in mat_index:
            return mat_index[key]
        pbr = {
            "baseColorFactor": hex_color(color),
            "metallicFactor": metal,
            "roughnessFactor": rough,
        }
        mat = {"name": "emit" if emit else "solid", "doubleSided": True, "pbrMetallicRoughness": pbr}
        if emit:
            mat["emissiveFactor"] = hex_color(emit)[:3]
        materials.append(mat)
        idx = len(materials) - 1
        mat_index[key] = idx
        return idx

    for part in parts:
        prim_fn = PRIMS[part["prim"]]
        pos, nor, uv, idx = prim_fn(*part["args"])

        p_bytes = b"".join(struct.pack("<3f", *v) for v in pos)
        n_bytes = b"".join(struct.pack("<3f", *v) for v in nor)
        u_bytes = b"".join(struct.pack("<2f", *v) for v in uv)
        i_bytes = b"".join(struct.pack("<H", v) for v in idx)

        pv = add_view(p_bytes, TARGET_ARRAY)
        nv = add_view(n_bytes, TARGET_ARRAY)
        uv_v = add_view(u_bytes, TARGET_ARRAY)
        iv = add_view(i_bytes, TARGET_ELEMENT)

        mn = [min(v[k] for v in pos) for k in range(3)]
        mx = [max(v[k] for v in pos) for k in range(3)]
        a_pos = accessor(pv, COMP_FLOAT, len(pos), "VEC3", (mn, mx))
        a_nor = accessor(nv, COMP_FLOAT, len(nor), "VEC3")
        a_uv = accessor(uv_v, COMP_FLOAT, len(uv), "VEC2")
        a_idx = accessor(iv, COMP_USHORT, len(idx), "SCALAR")

        mi = material_for(part.get("color", "#808080"), part.get("emit"),
                          part.get("metal", 0.0), part.get("rough", 0.85))
        mesh = {"name": part.get("name", "mesh"), "primitives": [{
            "attributes": {"POSITION": a_pos, "NORMAL": a_nor, "TEXCOORD_0": a_uv},
            "indices": a_idx,
            "material": mi,
        }]}
        meshes.append(mesh)
        node = {"mesh": len(meshes) - 1, "name": part.get("name", "node")}
        if part.get("trans"):
            node["translation"] = [float(v) for v in part["trans"]]
        nodes.append(node)

    while len(blob) % 4:
        blob.append(0)

    gltf = {
        "asset": {"generator": "wp04-gen_models.py", "version": "2.0"},
        "scene": 0,
        "scenes": [{"name": "Scene", "nodes": list(range(len(nodes)))}],
        "nodes": nodes,
        "meshes": meshes,
        "materials": materials,
        "accessors": accessors,
        "bufferViews": buffer_views,
        "buffers": [{"byteLength": len(blob)}],
    }
    json_bytes = json.dumps(gltf, separators=(",", ":"), ensure_ascii=False).encode("utf-8")
    while len(json_bytes) % 4:
        json_bytes += b" "

    total = 12 + 8 + len(json_bytes) + 8 + len(blob)
    out = bytearray()
    out.extend(struct.pack("<III", 0x46546C67, 2, total))
    out.extend(struct.pack("<II", len(json_bytes), 0x4E4F534A))
    out.extend(json_bytes)
    out.extend(struct.pack("<II", len(blob), 0x004E4942))
    out.extend(blob)
    return bytes(out), sum(len(PRIMS[p["prim"]](*p["args"])[3]) // 3 for p in parts)


# --------------------------------------------------------------------------
# 资产定义
#   每个资产：color/proxy/size(包围盒,用于 spec) + parts。
#   trans 把每个图元中心摆到脚底之上（脚底 y≈0）。
# --------------------------------------------------------------------------

A = {}

# === 地形场景件 ===
A["tile_tree"] = dict(color="#2f2b27", proxy="box", size=[1.2, 2.6, 1.2], parts=[
    dict(prim="cylinder", args=(0.16, 1.7, 8), color="#3b2d1f", rough=0.95, trans=(0, 0.85, 0), name="trunk"),
    dict(prim="sphere", args=(0.75, 10, 6), color="#1f2b1c", rough=1.0, trans=(0, 2.1, 0), name="crown_a"),
    dict(prim="sphere", args=(0.55, 10, 6), color="#273420", rough=1.0, trans=(0.35, 1.85, 0.2), name="crown_b"),
])
A["tile_natural_fire"] = dict(color="#5a5040", proxy="box", size=[1.2, 0.9, 1.2], parts=[
    dict(prim="cylinder", args=(0.5, 0.3, 10), color="#4a4338", rough=0.95, trans=(0, 0.15, 0), name="stone_ring"),
    dict(prim="cone", args=(0.28, 0.7, 8), color="#ff9a3c", emit="#ff7a1a", rough=0.5, trans=(0, 0.55, 0), name="flame_emit"),
])
A["tile_blood_pool"] = dict(color="#3a0d0d", proxy="quad", size=[1.9, 0.06, 1.9], parts=[
    dict(prim="quad", args=(1.9, 1.9), color="#3a0d0d", emit="#1a0303", rough=0.4, trans=(0, 0.02, 0), name="pool_emit"),
    dict(prim="sphere", args=(0.22, 8, 5), color="#4a1010", emit="#220404", rough=0.5, trans=(0.4, 0.05, -0.3), name="clot_emit"),
])

# === 元素特效（自发光）===
A["fx_elem_fire"] = dict(color="#ff7a1a", proxy="sphere", size=[0.7, 1.0, 0.7], parts=[
    dict(prim="cone", args=(0.32, 0.9, 8), color="#ff8a2a", emit="#ff6a10", rough=0.5, trans=(0, 0.45, 0), name="core_emit"),
    dict(prim="cone", args=(0.18, 0.6, 8), color="#ffd36a", emit="#ffc040", rough=0.5, trans=(0.12, 0.4, 0.08), name="spark_emit"),
])
A["fx_elem_water"] = dict(color="#3aa0d8", proxy="sphere", size=[0.8, 0.9, 0.8], parts=[
    dict(prim="sphere", args=(0.36, 10, 6), color="#2e86bd", emit="#1a5a8a", rough=0.25, trans=(0, 0.4, 0), name="drop_emit"),
    dict(prim="sphere", args=(0.16, 8, 5), color="#6fc4ea", emit="#3a9ad0", rough=0.25, trans=(0.28, 0.7, 0.1), name="splash_emit"),
])
A["fx_elem_electric"] = dict(color="#bfe9ff", proxy="sphere", size=[0.9, 1.1, 0.9], parts=[
    dict(prim="cone", args=(0.12, 1.0, 6), color="#dff4ff", emit="#9fd8ff", rough=0.3, trans=(0, 0.5, 0), name="bolt_a_emit"),
    dict(prim="cone", args=(0.1, 0.8, 6), color="#bfe9ff", emit="#7ac8ff", rough=0.3, trans=(0.2, 0.42, 0.12), name="bolt_b_emit"),
    dict(prim="cone", args=(0.1, 0.7, 6), color="#eaf8ff", emit="#aae0ff", rough=0.3, trans=(-0.18, 0.38, -0.1), name="bolt_c_emit"),
])
A["fx_elem_poison"] = dict(color="#7ac03a", proxy="sphere", size=[0.8, 0.9, 0.8], parts=[
    dict(prim="sphere", args=(0.34, 10, 6), color="#5a9a2a", emit="#4a8a1a", rough=0.6, trans=(0, 0.38, 0), name="cloud_a_emit"),
    dict(prim="sphere", args=(0.24, 8, 5), color="#8fd04a", emit="#6ab02a", rough=0.6, trans=(0.3, 0.55, 0.15), name="cloud_b_emit"),
])
A["fx_elem_grass"] = dict(color="#4a8a3a", proxy="sphere", size=[0.8, 0.9, 0.8], parts=[
    dict(prim="cone", args=(0.14, 0.85, 6), color="#4a8a3a", emit="#2a5a1a", rough=0.7, trans=(0, 0.42, 0), name="blade_a_emit"),
    dict(prim="cone", args=(0.12, 0.7, 6), color="#6aaa4a", emit="#3a7a2a", rough=0.7, trans=(0.22, 0.36, 0.1), name="blade_b_emit"),
    dict(prim="cone", args=(0.12, 0.65, 6), color="#3a7a2a", emit="#2a5a1a", rough=0.7, trans=(-0.2, 0.33, -0.12), name="blade_c_emit"),
])

# === 理智/血雾特效（自发光）===
A["fx_sanity_vignette"] = dict(color="#12060f", proxy="quad", size=[2.0, 0.05, 2.0], parts=[
    dict(prim="quad", args=(2.0, 2.0), color="#1a0a16", emit="#12040e", rough=0.9, trans=(0, 0.01, 0), name="edge_emit"),
])
A["fx_sanity_phantom"] = dict(color="#6a4a8a", proxy="sphere", size=[0.9, 1.4, 0.9], parts=[
    dict(prim="sphere", args=(0.36, 10, 6), color="#5a3a7a", emit="#3a1a5a", rough=0.8, trans=(0, 0.7, 0), name="figure_emit"),
    dict(prim="cone", args=(0.3, 0.7, 8), color="#4a2a6a", emit="#2a0a4a", rough=0.8, trans=(0, 0.35, 0), name="wisp_emit"),
])
A["fx_blood_mist"] = dict(color="#5a1414", proxy="sphere", size=[1.6, 1.0, 1.6], parts=[
    dict(prim="sphere", args=(0.55, 10, 6), color="#5a1414", emit="#3a0808", rough=0.7, trans=(0, 0.4, 0), name="mist_a_emit"),
    dict(prim="sphere", args=(0.42, 8, 5), color="#6a1a1a", emit="#420a0a", rough=0.7, trans=(0.5, 0.34, 0.2), name="mist_b_emit"),
    dict(prim="sphere", args=(0.38, 8, 5), color="#4a1010", emit="#2a0606", rough=0.7, trans=(-0.45, 0.3, -0.25), name="mist_c_emit"),
])
A["fx_dark_mask"] = dict(color="#05060a", proxy="quad", size=[3.0, 0.04, 3.0], parts=[
    dict(prim="quad", args=(3.0, 3.0), color="#05060a", rough=1.0, trans=(0, 0.01, 0), name="mask"),
])
A["fx_pickup_text"] = dict(color="#e8e2d4", proxy="quad", size=[0.6, 0.6, 0.02], parts=[
    dict(prim="quad", args=(0.6, 0.6), color="#e8e2d4", emit="#8a8068", rough=0.9, trans=(0, 0.3, 0), name="label_emit"),
])
A["fx_wood_fire"] = dict(color="#ff9a3c", proxy="sphere", size=[0.7, 1.0, 0.7], parts=[
    dict(prim="cylinder", args=(0.12, 0.4, 8), color="#4a3320", rough=1.0, trans=(0, 0.2, 0), name="log"),
    dict(prim="cone", args=(0.3, 0.8, 8), color="#ff9a3c", emit="#ff7a1a", rough=0.5, trans=(0, 0.65, 0), name="flame_emit"),
])

# === 物品与掉落物 ===
A["item_dry_food"] = dict(color="#a8895a", proxy="box", size=[0.4, 0.22, 0.3], parts=[
    dict(prim="box", args=(0.4, 0.18, 0.3), color="#a8895a", rough=0.95, trans=(0, 0.09, 0), name="ration"),
    dict(prim="box", args=(0.3, 0.12, 0.22), color="#8a6f45", rough=0.95, trans=(0.05, 0.22, 0.03), name="ration_2"),
])
A["item_meat"] = dict(color="#7a2a2a", proxy="box", size=[0.4, 0.3, 0.32], parts=[
    dict(prim="sphere", args=(0.2, 8, 5), color="#7a2a2a", rough=0.8, trans=(0, 0.16, 0), name="flesh"),
    dict(prim="sphere", args=(0.1, 8, 5), color="#a04040", rough=0.8, trans=(0.12, 0.24, 0.08), name="fat"),
])
A["item_water"] = dict(color="#3a86bd", proxy="cylinder", size=[0.28, 0.45, 0.28], parts=[
    dict(prim="cylinder", args=(0.13, 0.4, 10), color="#3a86bd", rough=0.3, trans=(0, 0.2, 0), name="flask"),
    dict(prim="cylinder", args=(0.06, 0.1, 8), color="#6a5a3a", rough=0.8, trans=(0, 0.45, 0), name="cork"),
])
A["item_guipi"] = dict(color="#5a3a2a", proxy="quad", size=[0.5, 0.1, 0.4], parts=[
    dict(prim="quad", args=(0.5, 0.4), color="#5a3a2a", rough=0.95, trans=(0, 0.05, 0), name="hide"),
    dict(prim="quad", args=(0.3, 0.25), color="#6a4a38", rough=0.95, trans=(0.08, 0.06, 0.05), name="fold"),
])
A["item_seed_wheat"] = dict(color="#c8a84a", proxy="sphere", size=[0.3, 0.2, 0.3], parts=[
    dict(prim="sphere", args=(0.09, 8, 5), color="#c8a84a", rough=0.9, trans=(-0.08, 0.09, 0), name="seed_a"),
    dict(prim="sphere", args=(0.09, 8, 5), color="#d8b84a", rough=0.9, trans=(0.08, 0.09, 0.05), name="seed_b"),
    dict(prim="sphere", args=(0.08, 8, 5), color="#b8983a", rough=0.9, trans=(0, 0.09, -0.1), name="seed_c"),
])
for _pill, _color in (("heal", "#3aaa5a"), ("might", "#c0392b"), ("swift", "#3a86bd")):
    A["item_pill_" + _pill] = dict(color=_color, proxy="cylinder", size=[0.22, 0.4, 0.22], parts=[
        dict(prim="cylinder", args=(0.09, 0.32, 10), color="#d8d0b8", rough=0.3, trans=(0, 0.16, 0), name="vial"),
        dict(prim="cylinder", args=(0.095, 0.18, 10), color=_color, emit=_color, rough=0.3, trans=(0, 0.12, 0), name="liquid_emit"),
        dict(prim="cylinder", args=(0.055, 0.08, 8), color="#6a5a3a", rough=0.8, trans=(0, 0.36, 0), name="cork"),
    ])

# 珍宝类
A["item_treasure_bitian_organ"] = dict(color="#6a1a2a", proxy="sphere", size=[0.35, 0.4, 0.3], parts=[
    dict(prim="sphere", args=(0.16, 10, 6), color="#6a1a2a", emit="#3a0810", rough=0.5, trans=(0, 0.2, 0), name="organ_emit"),
    dict(prim="cylinder", args=(0.05, 0.25, 8), color="#8a2a3a", emit="#5a1018", rough=0.5, trans=(0.1, 0.3, 0.05), name="vessel_emit"),
])
A["item_treasure_fantian_seal"] = dict(color="#c8a040", proxy="box", size=[0.36, 0.5, 0.36], parts=[
    dict(prim="box", args=(0.36, 0.4, 0.36), color="#b89030", metal=0.6, rough=0.4, trans=(0, 0.2, 0), name="seal"),
    dict(prim="cylinder", args=(0.14, 0.12, 8), color="#e8c860", metal=0.6, rough=0.35, trans=(0, 0.46, 0), name="knob"),
])
A["item_treasure_glass_doll"] = dict(color="#8ad0d8", proxy="sphere", size=[0.3, 0.55, 0.3], parts=[
    dict(prim="sphere", args=(0.13, 10, 6), color="#8ad0d8", emit="#4a9aa8", rough=0.15, trans=(0, 0.42, 0), name="head_emit"),
    dict(prim="cone", args=(0.14, 0.35, 8), color="#6ab0bd", emit="#3a8a98", rough=0.15, trans=(0, 0.18, 0), name="body_emit"),
])
A["item_treasure_skin"] = dict(color="#7a5a38", proxy="quad", size=[0.5, 0.1, 0.42], parts=[
    dict(prim="quad", args=(0.5, 0.42), color="#7a5a38", rough=0.9, trans=(0, 0.05, 0), name="skin"),
    dict(prim="sphere", args=(0.08, 8, 5), color="#9a7a48", emit="#5a3a18", rough=0.7, trans=(0.1, 0.09, 0.05), name="rune_emit"),
])
A["item_treasure_snow_lotus"] = dict(color="#d8e8f0", proxy="sphere", size=[0.42, 0.4, 0.42], parts=[
    dict(prim="cone", args=(0.12, 0.35, 6), color="#d8e8f0", emit="#8ab0c8", rough=0.4, trans=(0, 0.2, 0), name="core_emit"),
    dict(prim="cone", args=(0.1, 0.3, 6), color="#eef6fa", emit="#aad0e0", rough=0.4, trans=(0.18, 0.16, 0), name="petal_a_emit"),
    dict(prim="cone", args=(0.1, 0.3, 6), color="#eef6fa", emit="#aad0e0", rough=0.4, trans=(-0.18, 0.16, 0.05), name="petal_b_emit"),
])
A["item_treasure_tiandao_stone"] = dict(color="#8a6ad0", proxy="sphere", size=[0.38, 0.45, 0.36], parts=[
    dict(prim="sphere", args=(0.2, 8, 6), color="#8a6ad0", emit="#5a3aa8", rough=0.3, trans=(0, 0.24, 0), name="stone_emit"),
    dict(prim="cone", args=(0.08, 0.2, 6), color="#c8a8f0", emit="#9a7ad8", rough=0.3, trans=(0, 0.42, 0), name="tip_emit"),
])
A["item_treasure_tianyun"] = dict(color="#c8d8e8", proxy="sphere", size=[0.5, 0.4, 0.45], parts=[
    dict(prim="sphere", args=(0.22, 10, 6), color="#c8d8e8", emit="#8aa8c8", rough=0.5, trans=(0, 0.22, 0), name="cloud_a_emit"),
    dict(prim="sphere", args=(0.16, 8, 5), color="#e0ecf6", emit="#aac8e0", rough=0.5, trans=(0.2, 0.28, 0.08), name="cloud_b_emit"),
])
A["item_treasure_wen_tian_xiang"] = dict(color="#a87a3a", proxy="cylinder", size=[0.2, 0.5, 0.2], parts=[
    dict(prim="cylinder", args=(0.06, 0.38, 8), color="#5a3a1a", rough=0.9, trans=(0, 0.19, 0), name="stick"),
    dict(prim="sphere", args=(0.09, 8, 5), color="#a87a3a", emit="#7a4a1a", rough=0.6, trans=(0, 0.42, 0), name="ember_emit"),
])


def main():
    dry = "--dry-run" in sys.argv
    print("=== WP-04 程序化 GLB 生成 ===")
    print("待生成资产：%d 个" % len(A))
    for k in sorted(A):
        print("  " + k)
    if dry:
        print("(dry-run，未写文件)")
        return

    MODELS.mkdir(parents=True, exist_ok=True)
    manifest = json.loads(MANIFEST.read_text(encoding="utf-8"))
    assets = manifest.setdefault("assets", {})

    total_tris = 0
    for aid, spec in sorted(A.items()):
        data, tris = build_glb(spec["parts"])
        fname = "%s_%s.glb" % (PREFIX, aid)
        (MODELS / fname).write_bytes(data)
        total_tris += tris
        assets[aid] = {
            "file": "res://assets/models/" + fname,
            "kind": "model",
            "source": "wp04-proc",
            "spec": {
                "anchor": [0, 0, 0],
                "anims": [],
                "color": spec["color"],
                "facing": "+x",
                "proxy": spec["proxy"],
                "scale": 1,
                "size": spec["size"],
            },
            "tris": tris,
        }

    MANIFEST.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print("生成完成：%d 个 GLB，登记三角面合计 %d" % (len(A), total_tris))
    print("manifest 资产总数：%d" % len(assets))
    digest = hashlib.sha256(( ",".join(sorted(A)) ).encode()).hexdigest()[:12]
    print("资产集合校验：%s" % digest)


if __name__ == "__main__":
    main()
