# audio 模块 —— 音频

契约 1.13 起提供 `Services.AUDIO`。依据 `docs/MASTER_TASKBOARD.md` WP-01（A-01~A-15）。

## 对外能力

| 接口 | 说明 |
|---|---|
| `play_sfx(name, pos?)` | 播放短音效；带位置时按相机距离衰减、变闷。循环音不占并发槽，返回是否播放 |
| `play_bgm(name)` | 切 BGM，同名重复调用不产生新请求 |
| `set_volume(kind, v)` / `volume_of(kind)` | 五条总线音量，0~1 |
| `buses()` | `["Master", "BGM", "SFX", "UI", "Ambient"]` |
| `gain_at(pos)` / `muffle_at(pos)` | 3D 衰减系数（1 满音量 / 0 听不见）与闷度（0 清晰 / 1 全闷） |
| `sfx_calls()` / `bgm_calls()` / `stop_calls()` | 表现层消费的调用记录 |
| `current_bgm()` / `active_count()` / `crossfade()` | 状态查询 |

## 数据驱动

全部响动来自 `data/config/audio.json`：
- `sounds`：音效名 → 文件 / 总线 / 是否循环
- `eventSfx`：事件名 → 音效名（改这里就能换音效，不改代码）
- `monsterCry`：诡物种类 → 叫声（每怪一个）
- `phaseBgm` / `bossBgm` / `bgm`：时段与 Boss 的 BGM 切换
- `sanitySfx`：理智档位（中文，与 `mind.json` 一致）→ 心跳 / 耳鸣 / 幻听
- `fuelWarnRatio`：燃料低于该比例播噼啪紧迫音
- `maxConcurrent` / `sfxTtl` / `refDistance` / `maxDistance` / `muffleStart` / `muffleEnd`：并发与 3D 参数

## 表现层接线

`render/audio_view.gd` 每帧消费 `sfx_calls` / `bgm_calls` / `stop_calls`：
- 非循环音效建一次性 `AudioStreamPlayer`，播完回收（最多 16 个 voice）
- 循环音效（燃烧、雨、心跳）单实例循环，收到 stop 才释放
- BGM 独立播放器，切换时按 `crossfade` 淡入

主场景在模块装好后创建 `AudioView` 并每帧 `flush()`；HUD 的 BGM/SFX/UI/Ambient 四条滑条写回服务并存入 `user://audio.cfg`，启动时读回。

## 资产

`assets/audio/sfx/` 36 个短音效、`assets/audio/bgm/` 4 首 BGM，均为 22050 Hz 单声道 WAV，由 `tools/gen_audio.py` 用 Python 标准库合成（可复现，无需编码器）。环境装了 ffmpeg 后可转 OGG 并在配置里换扩展名。

## 硬规则

- 模块不持有节点，只产生"该响什么"的判定；节点归表现层
- 未知音效名 / 未知总线一律拒绝，不静默播错
- 循环音效不占并发槽，避免燃烧循环挤掉战斗音
- 相机固定 42 米外，3D 音效必须做距离补偿，圈外诡物声音更远更闷
