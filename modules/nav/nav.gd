class_name NavModule
extends Module
## 网格寻路服务：给定起点终点，返回绕开不可通行格的路径。
##
## 地图是字符网格（rows + legend），中心在世界原点，cellSize 是每格边长。
## 用 A* 搜索，启发函数为网格距离；平局用固定的 f → g → 列 → 行 顺序打破，
## 所以同输入一定得到同输出。飞行单位不走这里（由调用方直线飞行）。
##
## 对外能力（服务名见 core/services.gd）：
##   find_path(from, to) -> Array[Vector3]  路径点，含终点；不可达返回空数组
##   is_walkable(pos) -> bool
##   nearest_walkable(pos) -> Vector3
##   cell_of(pos) -> Vector2i
##   center_of(cell) -> Vector3
##   set_blocked(pos, blocked) / is_blocked(pos)  城墙动态阻挡
##
## 数值来自 data/config/nav.json（allowDiagonal / maxSearchSteps / smoothPath）。

const INF_POS := 999999.0

var _map: Dictionary = {}
var _rows: Array = []
var _legend: Dictionary = {}
var _cell: float = 2.0
var _cols: int = 0
var _row_count: int = 0
var _allow_diagonal: bool = true
var _max_steps: int = 4096
var _smooth: bool = true

## 动态阻挡格（城墙）：key 为 "c,r"。和地图静态 rock 一样参与寻路。
var blocked: Dictionary = {}


func _init() -> void:
	module_name = Services.NAV


func setup(game: Object) -> void:
	super.setup(game)
	game.register_service(Services.NAV, self)
	var cfg: Dictionary = game.data().call("cfg", "nav")
	_allow_diagonal = bool(cfg.get("allowDiagonal", true))
	_max_steps = int(cfg.get("maxSearchSteps", 4096))
	_smooth = bool(cfg.get("smoothPath", true))
	var map_id := str(cfg.get("mapId", ""))
	_map = game.data().call("map", map_id) if not map_id.is_empty() else {}
	_rows = _map.get("rows", [])
	_legend = _map.get("legend", {})
	_cell = float(_map.get("cellSize", 2.0))
	if not _rows.is_empty():
		_row_count = _rows.size()
		_cols = str(_rows[0]).length()


# ---------- 对外服务 ----------

## 世界坐标 → 格子坐标。地图为空或越界仍返回算出来的格子（is_walkable 会判 false）。
func cell_of(pos: Vector3) -> Vector2i:
	if _row_count == 0 or _cols == 0:
		return Vector2i(-1, -1)
	var c := int(round(pos.x / _cell + float(_cols - 1) * 0.5))
	var r := int(round(pos.z / _cell + float(_row_count - 1) * 0.5))
	return Vector2i(c, r)


## 格子坐标 → 世界坐标（格子中心）。
func center_of(cell: Vector2i) -> Vector3:
	var origin_x := -float(_cols - 1) * _cell * 0.5
	var origin_z := -float(_row_count - 1) * _cell * 0.5
	return Vector3(origin_x + float(cell.x) * _cell, 0.0, origin_z + float(cell.y) * _cell)


## 该位置是否可通行。
func is_walkable(pos: Vector3) -> bool:
	return _walkable_cell(cell_of(pos))


## 城墙占位：标记/取消某格可通行。按格子中心对齐，拆墙时传同一位置即可。
func set_blocked(pos: Vector3, is_blocked: bool) -> void:
	var key := _key(cell_of(pos))
	if is_blocked:
		blocked[key] = true
	else:
		blocked.erase(key)


## 该位置是否被动态阻挡（城墙）。
func is_blocked(pos: Vector3) -> bool:
	return blocked.has(_key(cell_of(pos)))


## 最近的可通行点。目标落在岩石上时用；找不到返回远处哨兵 Vector3(INF_POS, 0, INF_POS)。
func nearest_walkable(pos: Vector3) -> Vector3:
	if _row_count == 0:
		return Vector3(INF_POS, 0.0, INF_POS)
	var start := cell_of(pos)
	if _walkable_cell(start):
		return center_of(start)
	var max_radius := maxi(_cols, _row_count)
	for radius: int in range(1, max_radius + 1):
		for dr: int in range(-radius, radius + 1):
			for dc: int in range(-radius, radius + 1):
				if maxi(abs(dr), abs(dc)) != radius:
					continue
				var cell := Vector2i(start.x + dc, start.y + dr)
				if _walkable_cell(cell):
					return center_of(cell)
	return Vector3(INF_POS, 0.0, INF_POS)


## 找路径。含起点（当前位置）与终点中心；不可达返回空数组。
func find_path(from: Vector3, to: Vector3) -> Array[Vector3]:
	var result: Array[Vector3] = []
	if _row_count == 0:
		return result

	var start := cell_of(from)
	if not _walkable_cell(start):
		var snap := nearest_walkable(from)
		if snap.x >= INF_POS * 0.5:
			return result
		start = cell_of(snap)
	var goal := cell_of(nearest_walkable(to))
	if not _walkable_cell(goal):
		return result

	var open: Array[Vector2i] = [start]
	var closed: Dictionary = {}
	var came: Dictionary = {}
	var g_score: Dictionary = {_key(start): 0.0}
	var f_score: Dictionary = {_key(start): _heuristic(start, goal)}
	var found := false
	var steps := 0

	while not open.is_empty() and steps < _max_steps:
		steps += 1
		var best := 0
		for i: int in range(1, open.size()):
			if _is_better(open[i], open[best], f_score, g_score):
				best = i
		var cur: Vector2i = open[best]
		open.remove_at(best)
		if cur == goal:
			found = true
			break
		closed[_key(cur)] = true
		for next_cell: Vector2i in _neighbors(cur):
			var nk := _key(next_cell)
			if closed.has(nk):
				continue
			var tentative := float(g_score.get(_key(cur), INF_POS)) + _cost(cur, next_cell)
			if tentative < float(g_score.get(nk, INF_POS)):
				came[nk] = cur
				g_score[nk] = tentative
				f_score[nk] = tentative + _heuristic(next_cell, goal)
				if not _has_cell(open, next_cell):
					open.append(next_cell)

	if not found:
		return result

	var cells: Array[Vector2i] = []
	var cur: Vector2i = goal
	cells.append(cur)
	while came.has(_key(cur)):
		cur = came[_key(cur)]
		cells.append(cur)
	cells.reverse()

	result.append(Vector3(from.x, 0.0, from.z))
	for cell: Vector2i in cells:
		result.append(center_of(cell))
	if _smooth:
		return _smooth_path(result)
	return result


# ---------- 内部 ----------

func _in_bounds(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.x < _cols and cell.y >= 0 and cell.y < _row_count


func _walkable_cell(cell: Vector2i) -> bool:
	if not _in_bounds(cell):
		return false
	if blocked.has(_key(cell)):
		return false
	if cell.y < 0 or cell.y >= _rows.size():
		return false
	var row := str(_rows[cell.y])
	if cell.x < 0 or cell.x >= row.length():
		return false
	var ch := row[cell.x]
	if not _legend.has(ch):
		return false
	var entry: Dictionary = _legend[ch]
	return bool(entry.get("walkable", true))


func _key(cell: Vector2i) -> String:
	return "%d,%d" % [cell.x, cell.y]


func _has_cell(cells: Array[Vector2i], cell: Vector2i) -> bool:
	for c: Vector2i in cells:
		if c == cell:
			return true
	return false


func _neighbors(cell: Vector2i) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var dirs: Array = [[1, 0], [-1, 0], [0, 1], [0, -1]]
	if _allow_diagonal:
		dirs.append_array([[1, 1], [1, -1], [-1, 1], [-1, -1]])
	for d: Array in dirs:
		var dx := int(d[0])
		var dy := int(d[1])
		var next_cell := Vector2i(cell.x + dx, cell.y + dy)
		if not _walkable_cell(next_cell):
			continue
		if dx != 0 and dy != 0:
			# 斜走时两侧都要能过，避免从岩石角上"切"过去
			if not _walkable_cell(Vector2i(cell.x + dx, cell.y)):
				continue
			if not _walkable_cell(Vector2i(cell.x, cell.y + dy)):
				continue
		result.append(next_cell)
	return result


func _heuristic(a: Vector2i, b: Vector2i) -> float:
	var dx := float(a.x - b.x)
	var dy := float(a.y - b.y)
	if _allow_diagonal:
		return sqrt(dx * dx + dy * dy)
	return absf(dx) + absf(dy)


func _cost(a: Vector2i, b: Vector2i) -> float:
	return 1.41421356 if a.x != b.x and a.y != b.y else 1.0


func _is_better(a: Vector2i, b: Vector2i, f_score: Dictionary, g_score: Dictionary) -> bool:
	var fa := float(f_score.get(_key(a), INF_POS))
	var fb := float(f_score.get(_key(b), INF_POS))
	if not is_equal_approx(fa, fb):
		return fa < fb
	var ga := float(g_score.get(_key(a), INF_POS))
	var gb := float(g_score.get(_key(b), INF_POS))
	if not is_equal_approx(ga, gb):
		return ga < gb
	if a.x != b.x:
		return a.x < b.x
	return a.y < b.y


## 视线拉直：从当前点尽量直连到更远的路径点，只做表现平滑，不改变可达性。
func _smooth_path(path: Array[Vector3]) -> Array[Vector3]:
	if path.size() <= 2:
		return path
	var out: Array[Vector3] = []
	var i := 0
	while i < path.size():
		out.append(path[i])
		var j := path.size() - 1
		while j > i + 1 and not _line_clear(path[i], path[j]):
			j -= 1
		if j > i:
			out.append(path[j])
			i = j
		else:
			i += 1
	return out


func _line_clear(a: Vector3, b: Vector3) -> bool:
	var dist := Vector2(b.x - a.x, b.z - a.z).length()
	if dist <= 0.001:
		return true
	var samples := maxi(2, int(ceil(dist / maxf(_cell * 0.25, 0.1))))
	for i: int in range(1, samples + 1):
		var t := float(i) / float(samples)
		var p: Vector3 = a.lerp(b, t)
		if cell_of(p) == cell_of(a):
			continue
		if not is_walkable(p):
			return false
	return true
