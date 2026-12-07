#!/usr/bin/env python3
"""WP-11 图标与光标资产生成器（纯标准库）。

手写最小 PNG 编码器（zlib + struct），不依赖 Pillow / ImageMagick。
产出：
  assets/icons/cursor/*.png   12 种 32x32 光标，夜间亮色描边
  assets/icons/*.png          物品/装备/属性/元素/状态/建筑/词条/诡物/天气图标
  assets/icons/portrait/*.png 12 张 NPC 立绘（64x64 剪影）
确定性：固定调色板 + 固定形状，重复运行字节一致。

运行：python tools/gen_icons.py
"""
import math
import os
import struct
import zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def png(path, w, h, pixels):
    """pixels: list of (r,g,b,a) length w*h"""
    raw = bytearray()
    for y in range(h):
        raw.append(0)  # filter none
        for x in range(w):
            r, g, b, a = pixels[y * w + x]
            raw += bytes((r & 255, g & 255, b & 255, a & 255))
    comp = zlib.compress(bytes(raw), 9)

    def chunk(tag, data):
        c = struct.pack('>I', len(data)) + tag + data
        return c + struct.pack('>I', zlib.crc32(tag + data) & 0xFFFFFFFF)

    ihdr = struct.pack('>IIBBBBB', w, h, 8, 6, 0, 0, 0)
    out = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', ihdr) + chunk(b'IDAT', comp) + chunk(b'IEND', b'')
    full = os.path.join(ROOT, path)
    os.makedirs(os.path.dirname(full), exist_ok=True)
    with open(full, 'wb') as f:
        f.write(out)


def canvas(w, h, bg=(0, 0, 0, 0)):
    return [bg] * (w * h)


def put(px, w, x, y, color):
    if 0 <= x < w and 0 <= y < len(px) // w:
        px[y * w + x] = color


def line(px, w, x0, y0, x1, y1, color):
    dx, dy = x1 - x0, y1 - y0
    n = max(abs(dx), abs(dy), 1)
    for i in range(n + 1):
        put(px, w, int(x0 + dx * i / n), int(y0 + dy * i / n), color)


def circle(px, w, cx, cy, r, color, fill=False):
    for y in range(cy - r, cy + r + 1):
        for x in range(cx - r, cx + r + 1):
            d = math.hypot(x - cx, y - cy)
            if (fill and d <= r) or (not fill and abs(d - r) <= 0.8):
                put(px, w, x, y, color)


def rect(px, w, x0, y0, x1, y1, color, fill=False):
    if fill:
        for y in range(y0, y1 + 1):
            for x in range(x0, x1 + 1):
                put(px, w, x, y, color)
    else:
        line(px, w, x0, y0, x1, y0, color)
        line(px, w, x1, y0, x1, y1, color)
        line(px, w, x1, y1, x0, y1, color)
        line(px, w, x0, y1, x0, y0, color)


# 亮色描边色：夜间黑底也能看见
EDGE = (255, 240, 180, 255)
CORE = (255, 90, 70, 255)
GOLD = (255, 205, 80, 255)
CYAN = (120, 230, 255, 255)
PURPLE = (190, 130, 255, 255)
GREEN = (140, 230, 130, 255)
WHITE = (245, 245, 245, 255)
DARK = (45, 40, 60, 255)


def cursor(name, draw):
    px = canvas(32, 32)
    # 先画黑色底形，再画亮色描边，保证夜间可见
    draw(px, 32, EDGE)
    png(f'assets/icons/cursor/{name}.png', 32, 32, px)


def icon(name, draw, size=64):
    px = canvas(size, size)
    draw(px, size, WHITE)
    png(f'assets/icons/{name}.png', size, size, px)


def portrait(name, seed, color):
    px = canvas(64, 64)
    # 剪影立绘：肩 + 头 + 眼睛，配色由 NPC 决定
    rect(px, 64, 8, 40, 56, 63, color, fill=True)
    circle(px, 64, 32, 24, 14, color, fill=True)
    circle(px, 64, 26, 22, 2, EDGE, fill=True)
    circle(px, 64, 38, 22, 2, EDGE, fill=True)
    line(px, 64, 26, 32, 38, 32, DARK)
    png(f'assets/icons/portrait/{name}.png', 64, 64, px)


def main():
    # --- 12 种光标 ---
    cursor('default', lambda p, w, c: (line(p, w, 6, 4, 6, 24, c), line(p, w, 6, 4, 16, 14, c), line(p, w, 16, 14, 10, 15, c), line(p, w, 10, 15, 13, 21, c), line(p, w, 13, 21, 17, 18, c), line(p, w, 17, 18, 16, 14, c)))
    cursor('build', lambda p, w, c: (rect(p, w, 6, 12, 24, 26, c), line(p, w, 4, 12, 16, 4, c), line(p, w, 16, 4, 28, 12, c)))
    cursor('trap', lambda p, w, c: (circle(p, w, 16, 16, 9, c), line(p, w, 10, 22, 22, 10, c), line(p, w, 8, 26, 14, 20, c)))
    cursor('attack', lambda p, w, c: (line(p, w, 6, 26, 24, 6, c), line(p, w, 20, 6, 24, 6, c), line(p, w, 24, 6, 24, 10, c)))
    cursor('inspect', lambda p, w, c: (circle(p, w, 14, 14, 7, c), line(p, w, 19, 19, 27, 27, c)))
    cursor('forbid', lambda p, w, c: (circle(p, w, 16, 16, 10, c), line(p, w, 9, 9, 23, 23, c)))
    cursor('move', lambda p, w, c: (line(p, w, 16, 5, 16, 27, c), line(p, w, 16, 5, 11, 12, c), line(p, w, 16, 5, 21, 12, c)))
    cursor('fuel', lambda p, w, c: (rect(p, w, 11, 8, 21, 26, c), line(p, w, 14, 4, 18, 4, c), line(p, w, 16, 4, 16, 8, c)))
    cursor('repair', lambda p, w, c: (line(p, w, 8, 22, 18, 10, c), line(p, w, 18, 10, 23, 14, c), line(p, w, 23, 14, 12, 25, c)))
    cursor('quench', lambda p, w, c: (circle(p, w, 16, 18, 8, c), line(p, w, 16, 4, 16, 10, c), line(p, w, 10, 8, 13, 12, c), line(p, w, 22, 8, 19, 12, c)))
    cursor('pick', lambda p, w, c: (line(p, w, 8, 24, 20, 12, c), circle(p, w, 22, 10, 5, c), line(p, w, 6, 26, 10, 22, c)))
    cursor('wait', lambda p, w, c: (circle(p, w, 16, 16, 10, c), line(p, w, 16, 16, 16, 9, c), line(p, w, 16, 16, 22, 19, c)))

    # --- 图标 ---
    def gen(name, kind):
        return lambda p, w, c, k=kind: k(p, w, c)

    icons = {
        # 物品 10
        'item_guishi': gen('guishi', lambda p, w, c: circle(p, w, 32, 32, 20, GOLD, True)),
        'item_food': gen('food', lambda p, w, c: circle(p, w, 32, 34, 18, GREEN, True)),
        'item_wood': gen('wood', lambda p, w, c: rect(p, w, 18, 14, 46, 50, c, True)),
        'item_blueprint': gen('blueprint', lambda p, w, c: rect(p, w, 14, 18, 50, 46, CYAN)),
        'item_potion': gen('potion', lambda p, w, c: (rect(p, w, 26, 18, 38, 26, c), circle(p, w, 32, 40, 14, PURPLE, True))),
        'item_armor': gen('armor', lambda p, w, c: rect(p, w, 18, 16, 46, 48, c)),
        'item_weapon': gen('weapon', lambda p, w, c: (line(p, w, 16, 48, 46, 18, c), line(p, w, 14, 46, 22, 54, c))),
        'item_trinket': gen('trinket', lambda p, w, c: circle(p, w, 32, 32, 16, GOLD)),
        'item_seed': gen('seed', lambda p, w, c: circle(p, w, 32, 34, 10, GREEN, True)),
        'item_charcoal': gen('charcoal', lambda p, w, c: rect(p, w, 20, 20, 44, 44, DARK, True)),
        # 装备槽 3
        'slot_head': gen('head', lambda p, w, c: circle(p, w, 32, 28, 16, c)),
        'slot_hand': gen('hand', lambda p, w, c: rect(p, w, 24, 16, 40, 48, c)),
        'slot_trinket': gen('trinket_slot', lambda p, w, c: circle(p, w, 32, 32, 14, GOLD)),
        # 属性 7
        'attr_vit': gen('vit', lambda p, w, c: circle(p, w, 32, 32, 18, CORE, True)),
        'attr_str': gen('str', lambda p, w, c: rect(p, w, 22, 18, 42, 46, CORE, True)),
        'attr_agi': gen('agi', lambda p, w, c: (line(p, w, 14, 40, 32, 20, CYAN), line(p, w, 32, 20, 50, 40, CYAN))),
        'attr_per': gen('per', lambda p, w, c: circle(p, w, 32, 32, 20, CYAN)),
        'attr_spi': gen('spi', lambda p, w, c: circle(p, w, 32, 32, 16, PURPLE, True)),
        'attr_charm': gen('charm', lambda p, w, c: circle(p, w, 24, 28, 8, GOLD, True)),
        'attr_lead': gen('lead', lambda p, w, c: rect(p, w, 16, 30, 48, 42, GOLD, True)),
        # 元素 5
        'elem_fire': gen('elem_fire', lambda p, w, c: circle(p, w, 32, 38, 16, CORE, True)),
        'elem_water': gen('elem_water', lambda p, w, c: circle(p, w, 32, 40, 16, CYAN, True)),
        'elem_wood': gen('elem_wood', lambda p, w, c: rect(p, w, 28, 18, 36, 50, GREEN, True)),
        'elem_earth': gen('elem_earth', lambda p, w, c: rect(p, w, 16, 28, 48, 48, GOLD, True)),
        'elem_dark': gen('elem_dark', lambda p, w, c: circle(p, w, 32, 32, 18, PURPLE, True)),
        # 状态 4
        'stat_hp': gen('hp', lambda p, w, c: rect(p, w, 12, 24, 52, 40, CORE, True)),
        'stat_sanity': gen('sanity', lambda p, w, c: circle(p, w, 32, 32, 18, CYAN)),
        'stat_food': gen('foodstat', lambda p, w, c: circle(p, w, 32, 34, 16, GREEN, True)),
        'stat_stamina': gen('stamina', lambda p, w, c: rect(p, w, 20, 20, 44, 44, GOLD)),
        # 建筑 6
        'bld_fire': gen('bfire', lambda p, w, c: circle(p, w, 32, 38, 16, CORE, True)),
        'bld_tower': gen('btower', lambda p, w, c: rect(p, w, 20, 16, 44, 50, c)),
        'bld_wall': gen('bwall', lambda p, w, c: rect(p, w, 12, 24, 52, 44, c, True)),
        'bld_farm': gen('bfarm', lambda p, w, c: rect(p, w, 14, 26, 50, 46, GREEN, True)),
        'bld_trap': gen('btrap', lambda p, w, c: circle(p, w, 32, 32, 14, c)),
        'bld_grinder': gen('bgrinder', lambda p, w, c: circle(p, w, 32, 32, 18, DARK, True)),
        # 词条 11
        'perk_extra_shots': gen('ps1', lambda p, w, c: (line(p, w, 16, 48, 48, 16, c), line(p, w, 22, 48, 54, 16, c))),
        'perk_highground': gen('ps2', lambda p, w, c: (line(p, w, 12, 48, 32, 16, c), line(p, w, 32, 16, 52, 48, c))),
        'perk_volley': gen('ps3', lambda p, w, c: circle(p, w, 32, 32, 20, GOLD)),
        'perk_radius': gen('ps4', lambda p, w, c: circle(p, w, 32, 32, 22, CYAN)),
        'perk_deter': gen('ps5', lambda p, w, c: circle(p, w, 32, 32, 12, PURPLE, True)),
        'perk_thrift': gen('ps6', lambda p, w, c: rect(p, w, 18, 26, 46, 42, GOLD, True)),
        'perk_reinforced': gen('ps7', lambda p, w, c: rect(p, w, 14, 20, 50, 44, c)),
        'perk_burn': gen('ps8', lambda p, w, c: circle(p, w, 32, 36, 16, CORE, True)),
        'perk_vision': gen('ps9', lambda p, w, c: circle(p, w, 32, 32, 20, CYAN)),
        'perk_ammo': gen('ps10', lambda p, w, c: rect(p, w, 24, 16, 40, 48, GOLD, True)),
        'perk_law': gen('ps11', lambda p, w, c: circle(p, w, 32, 32, 18, PURPLE)),
        # 诡物剪影 17
        'mon_monkey_ghost': gen('m1', lambda p, w, c: circle(p, w, 32, 26, 14, PURPLE, True)),
        'mon_flesh_worm': gen('m2', lambda p, w, c: circle(p, w, 32, 40, 14, GREEN, True)),
        'mon_fake_person': gen('m3', lambda p, w, c: rect(p, w, 22, 14, 42, 52, PURPLE, True)),
        'mon_ghost_king': gen('m4', lambda p, w, c: (circle(p, w, 32, 28, 20, CORE, True), rect(p, w, 18, 44, 46, 52, CORE, True))),
        'mon_back_ghost': gen('m5', lambda p, w, c: (circle(p, w, 26, 26, 12, PURPLE, True), circle(p, w, 40, 34, 8, DARK, True))),
        'mon_day_ghost': gen('m6', lambda p, w, c: circle(p, w, 32, 32, 18, GOLD)),
        'mon_wall_charger': gen('m7', lambda p, w, c: rect(p, w, 16, 22, 48, 46, c, True)),
        'mon_mourner': gen('m8', lambda p, w, c: (circle(p, w, 32, 22, 12, PURPLE, True), circle(p, w, 32, 46, 8, GOLD, True))),
        'mon_lantern_wisp': gen('m9', lambda p, w, c: circle(p, w, 32, 32, 10, GOLD, True)),
        'mon_spit': gen('m10', lambda p, w, c: circle(p, w, 32, 34, 16, GREEN, True)),
        'mon_thorn': gen('m11', lambda p, w, c: circle(p, w, 32, 32, 20, GREEN)),
        'mon_yin_yang': gen('m12', lambda p, w, c: (circle(p, w, 24, 32, 12, DARK, True), circle(p, w, 40, 32, 12, WHITE, True))),
        'mon_giant_turtle': gen('m13', lambda p, w, c: circle(p, w, 32, 36, 20, GREEN, True)),
        'mon_octopus_king': gen('m14', lambda p, w, c: (circle(p, w, 32, 24, 16, PURPLE, True), line(p, w, 18, 34, 12, 52, PURPLE), line(p, w, 46, 34, 52, 52, PURPLE))),
        'mon_one_eye_king': gen('m15', lambda p, w, c: (circle(p, w, 32, 32, 20, CORE, True), circle(p, w, 32, 32, 6, EDGE, True))),
        'mon_sky_cover': gen('m16', lambda p, w, c: circle(p, w, 32, 30, 24, DARK, True)),
        'mon_earth_dragon': gen('m17', lambda p, w, c: (line(p, w, 10, 44, 54, 20, GOLD), circle(p, w, 54, 20, 8, GOLD, True))),
        # 天气 4
        'weather_clear': gen('wc', lambda p, w, c: circle(p, w, 32, 32, 14, GOLD, True)),
        'weather_rain': gen('wr', lambda p, w, c: (line(p, w, 20, 18, 16, 34, CYAN), line(p, w, 32, 18, 28, 34, CYAN), line(p, w, 44, 18, 40, 34, CYAN))),
        'weather_fog': gen('wf', lambda p, w, c: (line(p, w, 12, 26, 52, 26, WHITE), line(p, w, 16, 36, 48, 36, WHITE))),
        'weather_wind': gen('ww', lambda p, w, c: (line(p, w, 10, 24, 44, 24, CYAN), line(p, w, 16, 34, 52, 34, CYAN))),
    }
    for name, draw in icons.items():
        icon(name, draw)

    # 12 张 NPC 立绘
    names = ['que_hou', 'wang_kui', 'appraiser', 'chen_steward', 'monitor', 'merchant',
             'war_pavilion', 'trade_pavilion', 'dark_pavilion', 'doctor', 'cook', 'guard']
    colors = [PURPLE, GOLD, CYAN, CORE, GREEN, GOLD, CORE, GOLD, PURPLE, GREEN, GREEN, CYAN]
    for i, n in enumerate(names):
        portrait(n, i, colors[i % len(colors)])

    print(f'生成光标 12 个、图标 {len(icons)} 个、立绘 {len(names)} 张')


if __name__ == '__main__':
    main()
