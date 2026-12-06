# nav · 网格寻路

纯逻辑的 A* 寻路服务。地图是 `data/maps/site37.json` 的字符网格，地图中心在世界原点。

## 对外能力

- `find_path(from, to) -> Array[Vector3]`：含起点与终点；不可达返回空数组。
- `is_walkable(pos) -> bool`
- `nearest_walkable(pos) -> Vector3`：目标落在岩石上时返回最近的可通行格子中心。
- `cell_of(pos) -> Vector2i`、`center_of(cell) -> Vector3`

## 规则

- 只走 `legend[ch].walkable == true` 的格子；斜走要求两侧正交格都可通行。
- 平局按 f → g → 列 → 行 打破，不使用随机数，固定输入必然得到固定输出。
- 搜索步数上限与是否斜走、是否视线拉直都在 `data/config/nav.json`。
- 飞行单位（`altitude > 0`）由调用方直线移动，不走这个服务。

## 接入点

- `player.move_to()`：有 nav 服务时沿路径走。
- `monsters.tick()`：地面诡物趋光/追人沿路径走，飞行诡物直线飞。

这两个模块在没有 nav 服务时回退成直线移动，所以单模块测试不受影响。
