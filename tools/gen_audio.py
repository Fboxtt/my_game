#!/usr/bin/env python3
"""用 Python 标准库合成 WP-01 的音频资产（36 个短音效 + 4 首 BGM）。

无第三方依赖、无编码器要求：输出 22050 Hz / 16 bit / 单声道 WAV。
运行：python tools/gen_audio.py
确定性强：随机种子固定，重复运行得到同样的字节。
"""
import math
import os
import random
import struct
import wave

SR = 22050
random.seed(20261207)
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def write_wav(rel_path, samples):
    path = os.path.join(ROOT, rel_path)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(b"".join(struct.pack("<h", int(max(-1, min(1, s)) * 32767)) for s in samples))


def env(i, n, a=0.02, r=0.25):
    t = i / max(n - 1, 1)
    if t < a:
        return t / a
    if t > 1 - r:
        return max(0, (1 - t) / r)
    return 1.0


def tone(freq, dur, kind="sine", vol=0.6, sweep=0.0):
    n = int(SR * dur)
    out = []
    phase = 0.0
    for i in range(n):
        f = freq + sweep * (i / max(n - 1, 1))
        phase += 2 * math.pi * f / SR
        if kind == "square":
            s = 1.0 if math.sin(phase) >= 0 else -1.0
        elif kind == "saw":
            s = 2 * ((phase / (2 * math.pi)) % 1) - 1
        elif kind == "noise":
            s = random.uniform(-1, 1)
        else:
            s = math.sin(phase)
        out.append(s * vol * env(i, n))
    return out


def noise(dur, vol=0.5, lowpass=0.15):
    n = int(SR * dur)
    out = []
    last = 0.0
    for i in range(n):
        v = random.uniform(-1, 1)
        last = last * (1 - lowpass) + v * lowpass
        out.append(last * vol * env(i, n))
    return out


def mix(*parts):
    n = max(len(p) for p in parts)
    out = [0.0] * n
    for p in parts:
        for i, v in enumerate(p):
            out[i] += v
    return [v / max(1.0, len(parts)) for v in out]


def blend(*signals):
    out = []
    for s in signals:
        out.extend(s)
    return out


def build_sfx():
    sfx = {}
    sfx["build_place"] = mix(tone(440, 0.12, sweep=220), noise(0.08, 0.25))
    sfx["build_upgrade"] = mix(tone(330, 0.10), tone(440, 0.10), tone(660, 0.18))
    sfx["build_remove"] = mix(tone(300, 0.18, "saw", 0.4, -180), noise(0.12, 0.3))
    sfx["build_fail"] = tone(150, 0.25, "square", 0.35, -40)
    sfx["fire_low"] = blend(*[noise(0.08, 0.45, 0.4) for _ in range(6)])
    sfx["fire_out"] = mix(noise(0.5, 0.6, 0.08), tone(220, 0.4, vol=0.2, sweep=-160))
    sfx["fire_damaged"] = mix(tone(120, 0.3, "saw", 0.5, -60), noise(0.2, 0.4))
    sfx["fire_repaired"] = mix(tone(523, 0.12), tone(659, 0.12), tone(784, 0.2))
    sfx["tower_fire"] = mix(tone(880, 0.07, "square", 0.35, -500), noise(0.05, 0.25))
    sfx["arrow_hit"] = mix(noise(0.09, 0.5, 0.5), tone(180, 0.12, vol=0.3, sweep=-60))
    sfx["burn"] = noise(0.35, 0.5, 0.12)
    sfx["blast"] = mix(noise(0.6, 0.75, 0.05), tone(90, 0.5, vol=0.4, sweep=-50))
    sfx["monster_die"] = mix(tone(260, 0.35, "saw", 0.4, -180), noise(0.25, 0.35))
    sfx["monkey_ghost_cry"] = mix(tone(520, 0.28, vol=0.45, sweep=300), tone(780, 0.22, vol=0.2, sweep=-200))
    sfx["flesh_worm_cry"] = mix(tone(140, 0.35, "saw", 0.4, 60), noise(0.3, 0.2, 0.1))
    sfx["fake_person_cry"] = mix(tone(300, 0.5, vol=0.35, sweep=-120), tone(302, 0.5, vol=0.25, sweep=100))
    sfx["ghost_king_cry"] = mix(tone(110, 0.8, "saw", 0.5, 40), tone(220, 0.7, vol=0.3, sweep=-80), noise(0.7, 0.25, 0.05))
    sfx["ui_click"] = tone(880, 0.04, vol=0.4)
    sfx["ui_hover"] = tone(660, 0.03, vol=0.25)
    sfx["ui_open"] = mix(tone(440, 0.06), tone(660, 0.08))
    sfx["ui_close"] = mix(tone(660, 0.06), tone(440, 0.08))
    sfx["ui_error"] = tone(160, 0.18, "square", 0.35)
    sfx["ui_upgrade"] = blend(tone(523, 0.1), tone(659, 0.1), tone(784, 0.14), tone(1046, 0.2))
    sfx["rain"] = noise(1.2, 0.45, 0.08)
    sfx["wind"] = noise(1.2, 0.35, 0.03)
    sfx["distant_wave"] = mix(noise(1.0, 0.35, 0.02), tone(70, 0.9, vol=0.3))
    sfx["day_change"] = mix(tone(392, 0.2), tone(523, 0.3))
    sfx["night_change"] = mix(tone(330, 0.25), tone(220, 0.35))
    sfx["heartbeat"] = blend(*[mix(tone(60, 0.12, vol=0.7), tone(55, 0.14, vol=0.5)) for _ in range(4)])
    sfx["tinnitus"] = tone(4200, 1.0, vol=0.12)
    sfx["whisper"] = mix(noise(0.9, 0.3, 0.35), tone(2100, 0.8, vol=0.08, sweep=300))
    sfx["trap_throw"] = mix(noise(0.18, 0.35, 0.3), tone(500, 0.12, vol=0.25, sweep=-300))
    sfx["trap_spring"] = mix(tone(900, 0.06, "square", 0.4, -600), noise(0.1, 0.35))
    sfx["trap_reel"] = blend(*[tone(300 + 40 * k, 0.05, vol=0.3) for k in range(5)])
    sfx["boss_spawn"] = mix(tone(80, 1.2, "saw", 0.5, 30), noise(1.0, 0.3, 0.04))
    sfx["boss_bolt"] = mix(tone(700, 0.25, "square", 0.35, -500), noise(0.2, 0.35))
    for name, samples in sfx.items():
        write_wav(f"assets/audio/sfx/{name}.wav", samples)
    return sfx


def build_bgm(chords, bpm, base, dur=16.0):
    n = int(SR * dur)
    out = [0.0] * n
    beat = 60.0 / bpm
    for idx, freqs in enumerate(chords):
        start = int(idx * beat * 4 * SR)
        for f in freqs:
            for j in range(int(beat * 4 * SR)):
                p = start + j
                if p >= n:
                    break
                out[p] += 0.12 * math.sin(2 * math.pi * f * p / SR)
    for k in range(int(dur / beat)):
        p = int(k * beat * SR)
        for j in range(int(0.12 * SR)):
            if p + j < n:
                out[p + j] += 0.18 * math.sin(2 * math.pi * base * p / SR) * env(j, int(0.12 * SR))
    return [v * 0.55 for v in out]


def main():
    sfx = build_sfx()
    bgms = {
        "bgm_day": build_bgm([(262, 330, 392), (294, 349, 440), (330, 392, 494), (294, 349, 440)], 92, 65),
        "bgm_dusk": build_bgm([(220, 262, 330), (196, 247, 294), (220, 277, 330), (185, 233, 294)], 76, 55),
        "bgm_night": build_bgm([(165, 196, 247), (147, 175, 220), (165, 196, 247), (131, 165, 196)], 62, 45),
        "bgm_boss": build_bgm([(110, 131, 165), (117, 139, 175), (98, 123, 147), (110, 131, 165)], 108, 55),
    }
    for name, samples in bgms.items():
        write_wav(f"assets/audio/bgm/{name}.wav", samples)
    print(f"生成音效 {len(sfx)} 个，BGM {len(bgms)} 首")


if __name__ == "__main__":
    main()
