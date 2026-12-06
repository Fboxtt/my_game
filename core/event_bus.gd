extends Node
## 事件总线（autoload 名：Bus）
##
## 模块之间**唯一**的通信通道。模块不直接引用别的模块，只发事件、订阅事件。
## 这样加新模块不用改老模块，老模块也不知道新模块存在。
##
## 用法：
##     Bus.on("monster.killed", _on_killed)      # 订阅
##     Bus.emit("monster.killed", {"id": 1})      # 发布
##
## 事件名与载荷字段登记在 `core/events.gd`，改那里要走提案。

## 事件名 -> Array[Callable]
var _handlers: Dictionary = {}

## 统计：每个事件被触发的次数（调试与图谱校验用）
var emit_counts: Dictionary = {}


## 订阅事件。handler 收到一个 Dictionary 载荷。
##
## 同一 handler 重复订阅只保留一份。
## 注意：GDScript 的 lambda 用 `Array.has()` / `erase()` 找不到（内部比较方式不同），
## 但在循环里用 `==` 逐个比较是有效的——所以这里手写遍历去重。
func on(event: String, handler: Callable) -> void:
	if not _handlers.has(event):
		_handlers[event] = []
	var list: Array = _handlers[event]
	for existing: Callable in list:
		if existing == handler:
			return
	list.append(handler)


## 取消订阅。
func off(event: String, handler: Callable) -> void:
	if not _handlers.has(event):
		return
	var list: Array = _handlers[event]
	for i: int in range(list.size() - 1, -1, -1):
		var existing: Callable = list[i]
		if existing == handler:
			list.remove_at(i)
			return


## 发布事件。同步调用所有订阅者。
func emit(event: String, payload: Dictionary = {}) -> void:
	emit_counts[event] = int(emit_counts.get(event, 0)) + 1
	if not _handlers.has(event):
		return
	# 复制一份再遍历：订阅者在回调里增删订阅不会破坏本次遍历
	var list: Array = (_handlers[event] as Array).duplicate()
	for handler: Callable in list:
		if handler.is_valid():
			handler.call(payload)


## 清空所有订阅（测试用，避免用例之间互相污染）。
func reset() -> void:
	_handlers.clear()
	emit_counts.clear()


## 某事件当前的订阅者数量。
func handler_count(event: String) -> int:
	if not _handlers.has(event):
		return 0
	var list: Array = _handlers[event]
	return list.size()


## 所有有订阅者的事件名（事件图谱校验用）。
func subscribed_events() -> Array[String]:
	var result: Array[String] = []
	for key: String in _handlers.keys():
		result.append(key)
	return result
