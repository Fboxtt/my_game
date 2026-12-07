#!/usr/bin/env python3
"""资源台本地服务。

用法：
    python tools/hub_server.py            # 默认 http://127.0.0.1:8765
    python tools/hub_server.py --port 9000

只监听 127.0.0.1，不对外网暴露。

接口：
    GET  /                     界面
    GET  /api/data             采集结果 + 状态合并
    POST /api/state            保存任务状态（写 tools/hub/state.json）
    POST /api/evaluate         AI 评价（需云服务；未激活时返回可复制的提示词）
    GET  /assets/*             仓库资产文件（GLB / PNG / WAV）
    GET  /src/*                源库 game_source 文件（缩略图 / 源 GLB / 生成脚本）
    GET  /vendor/*             前端库
"""
from __future__ import annotations

import io
import json
import mimetypes
import os
import sys
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
HUB = os.path.join(ROOT, "tools", "hub")
DATA = os.path.join(HUB, "data.json")
STATE = os.path.join(HUB, "state.json")
UI = os.path.join(HUB, "ui")

# 资产源文件库（缩略图、源 GLB、Blender 生成脚本）。找不到就只是没有这些功能。
SRC_ROOT = os.environ.get("GAME_SOURCE", r"H:\game_source")

# 云服务配置：激活后把 publicConfig 写到这里，评价接口即可用
CLOUD = os.path.join(HUB, "cloud.json")

mimetypes.add_type("model/gltf-binary", ".glb")
mimetypes.add_type("audio/wav", ".wav")
mimetypes.add_type("text/x-python", ".py")


def read_json(path, default):
    try:
        with io.open(path, encoding="utf-8") as f:
            return json.load(f)
    except Exception:
        return default


def write_json(path, obj):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with io.open(path, "w", encoding="utf-8") as f:
        json.dump(obj, f, ensure_ascii=False, indent=1)


def merged_data():
    """采集结果 + 人工状态。state.json 覆盖 data.json 的 status。"""
    data = read_json(DATA, {"meta": {}, "stats": {}, "assets": [], "tasks": [], "commits": []})
    state = read_json(STATE, {})
    overrides = state.get("tasks", {})
    for t in data.get("tasks", []):
        ov = overrides.get(t["id"])
        if ov:
            t["status"] = ov.get("status", t["status"])
            t["note"] = ov.get("note", "")
    data["hasCloud"] = os.path.isfile(CLOUD)
    return data


def build_prompt(data):
    """拼给模型的提示词：要求 + 完成情况 + 要它输出什么。"""
    st = data.get("stats", {})
    tasks = data.get("tasks", [])
    by_status = {}
    for t in tasks:
        by_status.setdefault(t["status"], []).append(t)

    lines = []
    lines.append("你是这个游戏项目的总控 AI。下面是项目现状，请做评价并给出新任务建议。")
    lines.append("")
    lines.append("## 一、用户的原始要求（按时间）")
    lines.append(REQUIREMENTS.strip())
    lines.append("")
    lines.append("## 二、当前实测状态")
    lines.append(f"- 模块 {st.get('modules', 0)} 个，资产 {st.get('assetsTotal', 0)} 个"
                 f"（模型 {st.get('models', 0)} / 图标 {st.get('icons', 0)} /"
                 f" 光标 {st.get('cursors', 0)} / 立绘 {st.get('portraits', 0)}）")
    lines.append(f"- 有骨骼的模型 {st.get('modelsWithBones', 0)} 个，"
                 f"有动画的 {st.get('modelsWithAnims', 0)} 个，"
                 f"声明了运动部件的 {st.get('modelsWithSpecParts', 0)} 个")
    lines.append(f"- 三角面合计 {st.get('trisTotal', 0)}，单个最大 {st.get('trisMax', 0)}")
    lines.append(f"- 任务 {st.get('tasksTotal', 0)} 项："
                 + "，".join(f"{k} {len(v)}" for k, v in sorted(by_status.items())))
    lines.append("")
    lines.append("## 三、待办任务（未完成）")
    for t in by_status.get("todo", [])[:80]:
        lines.append(f"- [{t['id']}] {t['title']}"
                     + (f"（依赖 {t['deps']}）" if t.get("deps") else ""))
    lines.append("")
    lines.append("## 四、最近提交")
    for c in data.get("commits", [])[:25]:
        lines.append(f"- {c['date']} {c['hash']} {c['subject']}")
    lines.append("")
    lines.append("## 五、请输出（严格 JSON，不要多余文字）")
    lines.append("""{
  "score": 0-100 的整体进度评分,
  "summary": "两句话概括现状",
  "gaps": [ { "area": "领域", "problem": "具体问题", "severity": "high|medium|low" } ],
  "suggestions": [ { "id": "新任务编号如 XX-01", "title": "任务名", "pack": "所属工作包", "why": "为什么该做", "deps": "依赖", "priority": "P0|P1|P2" } ],
  "praise": [ "做得好的地方" ]
}""")
    return "\n".join(lines)


# 用户在对话里提过的要求，评价时作为「原始要求」喂给模型
REQUIREMENTS = """
1. 架构优先、模块解耦，其他 AI 可按任务单独立开发；JSON 为唯一数据源
2. 2.5D：真 3D 逻辑、固定视角
3. 人物要有升级系统、职业系统；人物和怪物要有各种属性（基础身体属性如理智）
4. 元素能力（火/水等）；部分有法则之力；魅力、他人评价、领导力
5. 普通建筑必须有模型和升级形态；会动人物/诡物用骨架，建筑运动用独立节点
6. 面板：背包、装备、人物面板都要有
7. 动物系统：无侵染区动物正常；侵染区动植物要么诡异化、要么变异适应；
   变异生物可以诡异生物为食；人吃它们也能增加超凡力量
8. 需要一个工具：查看美术资源与任务完成情况，主 AI 收集要求与子 AI 完成情况做评价，
   给出新任务建议；可视化任务；任务可链接到美术资产；美术资产可管理；能查看骨架和运动
"""


class Handler(BaseHTTPRequestHandler):
    server_version = "YongyeHub/1.0"

    def log_message(self, fmt, *args):
        pass  # 安静

    # ---------- 工具 ----------
    def _send(self, code, body, ctype="application/json; charset=utf-8"):
        if isinstance(body, str):
            body = body.encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def _send_file(self, path):
        if not os.path.isfile(path):
            return self._send(404, json.dumps({"error": "not found"}))
        ctype = mimetypes.guess_type(path)[0] or "application/octet-stream"
        with open(path, "rb") as f:
            blob = f.read()
        self.send_response(200)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(blob)))
        self.send_header("Cache-Control", "no-cache")
        self.end_headers()
        self.wfile.write(blob)

    def _safe_join(self, base, rel):
        rel = urllib.parse.unquote(rel).lstrip("/")
        full = os.path.normpath(os.path.join(base, rel))
        if not full.startswith(os.path.normpath(base)):
            return None
        return full

    # ---------- GET ----------
    def do_GET(self):
        p = urllib.parse.urlparse(self.path).path

        if p == "/" or p == "/index.html":
            return self._send_file(os.path.join(UI, "index.html"))
        if p == "/api/data":
            return self._send(200, json.dumps(merged_data(), ensure_ascii=False))
        if p == "/api/prompt":
            return self._send(200, json.dumps(
                {"prompt": build_prompt(merged_data())}, ensure_ascii=False))
        if p.startswith("/assets/"):
            return self._send_file(self._safe_join(os.path.join(ROOT, "assets"), p[8:]))
        # 源库（game_source）文件：缩略图、源 GLB、生成脚本、OBJ zip
        if p.startswith("/src/"):
            if not SRC_ROOT or not os.path.isdir(SRC_ROOT):
                return self._send(404, json.dumps({"error": "game_source 未找到"}))
            rel = urllib.parse.unquote(p[5:])
            # 源库里的 背景/（未授权小说）与 参考图片/ 不对外提供。
            # 服务虽然只听 127.0.0.1，但资源台界面会列出文件路径，
            # 不挡住就等于给了读取入口。
            norm = rel.replace("\\", "/").lstrip("/")
            if norm.startswith(("背景/", "参考图片/")) or norm.endswith(".txt"):
                return self._send(403, json.dumps({"error": "该路径不提供访问"}))
            return self._send_file(self._safe_join(SRC_ROOT, rel))
        if p.startswith("/ui/"):
            return self._send_file(self._safe_join(UI, p[4:]))
        return self._send(404, json.dumps({"error": "not found"}))

    # ---------- POST ----------
    def do_POST(self):
        p = urllib.parse.urlparse(self.path).path
        n = int(self.headers.get("Content-Length") or 0)
        raw = self.rfile.read(n) if n else b"{}"
        try:
            body = json.loads(raw.decode("utf-8"))
        except Exception:
            body = {}

        if p == "/api/state":
            state = read_json(STATE, {"tasks": {}})
            tid = body.get("id")
            if not tid:
                return self._send(400, json.dumps({"error": "no id"}))
            state.setdefault("tasks", {})[tid] = {
                "status": body.get("status", "todo"),
                "note": body.get("note", ""),
            }
            write_json(STATE, state)
            return self._send(200, json.dumps({"ok": True}))

        if p == "/api/evaluate":
            return self._evaluate(body)

        return self._send(404, json.dumps({"error": "not found"}))

    def _evaluate(self, body):
        """云服务未激活时返回提示词，让用户手动贴给 AI。"""
        data = merged_data()
        prompt = build_prompt(data)
        cfg = read_json(CLOUD, None)
        if not cfg:
            return self._send(200, json.dumps({
                "ok": False,
                "reason": "cloud_not_configured",
                "prompt": prompt,
                "hint": "云服务未激活：复制提示词，贴给主 AI，再把 JSON 结果贴回来。",
            }, ensure_ascii=False))

        # 云服务已配置：交给前端用 SDK 调，这里只回提示词与配置
        return self._send(200, json.dumps({
            "ok": True,
            "cloud": {
                "endpoint": cfg.get("endpoint"),
                "publishableKey": cfg.get("publishableKey"),
                "model": cfg.get("model", "hy4-flash"),
            },
            "prompt": prompt,
        }, ensure_ascii=False))


def main():
    port = 8765
    if "--port" in sys.argv:
        port = int(sys.argv[sys.argv.index("--port") + 1])

    if not os.path.isfile(DATA):
        print("未找到 tools/hub/data.json，先跑：python tools/hub_build.py")
        sys.exit(2)

    srv = ThreadingHTTPServer(("127.0.0.1", port), Handler)
    print(f"资源台已启动：http://127.0.0.1:{port}")
    print("按 Ctrl+C 停止")
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        print("\n已停止")


if __name__ == "__main__":
    main()
