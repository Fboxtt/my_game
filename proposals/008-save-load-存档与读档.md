# 提案 008：存档与读档（任务 14）

由总控（`integration`）在 `agent/integration` 分支实现。

## 新增事件与服务（向后兼容 → 契约 MINOR 升至 1.9）

| 类别 | 名称 | 载荷 / 用途 |
|---|---|---|
| — | — | 本提案不新增事件，也不新增服务；存档能力挂在 Game 主控上 |

## 机制

- `Module` 基类新增 `snapshot() -> Dictionary` 与 `restore(data) -> void`：
  默认反射收集模块字段，跳过配置缓存（以 `_cfg` / `_map` / `_rows` 等开头）与对象引用。
  模块可覆盖做定制。
- `SaveGame` 负责把 Vector3 / Vector2 编解码为带标记的字典，支持嵌套结构，
  并统一包一层 `{version, state}` 做 JSON 序列化。
- `Game` 新增 `save_state()` / `load_state()` / `save_json()` / `load_json()`：
  快照覆盖时钟、随机数（种子 + 发生器状态）与全部模块。
- `Rng` 新增 `save_state()` / `load_state()`，随机数发生器状态用字符串存，
  避免 JSON 对 64 位整数的精度丢失——读档后能续上同一串随机数。

## 兼容影响

- 不新增事件或服务，不升契约版本（仍为 1.8）。
- 不覆盖的模块继续用默认反射实现，行为不变。
- 核心测试与集成测试各加往返用例，`tools/check.sh` 全量校验通过。
