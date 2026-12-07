"""在桌面创建「永夜项目工具」文件夹并生成全部快捷方式。

用法：
    python tools/hub/make_desktop_shortcuts.py

依赖 mklnk.py（同目录）。不依赖 COM / pywin32。
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from mklnk import make_lnk  # noqa: E402

DESKTOP = os.path.join(os.environ.get("USERPROFILE", r"C:\Users\guo"), "Desktop")
FOLDER = os.path.join(DESKTOP, "永夜项目工具")

INTEG = r"H:\game_self\integration"
PLAN = r"H:\game_self\架构规划"
SRC = r"H:\game_source"
GODOT = r"H:\tools\godot\Godot_v4.5.1-stable_win64.exe"
GODOT_CONSOLE = r"H:\tools\godot\Godot_v4.5.1-stable_win64_console.exe"
# .md / .html 在本机没有文件关联，双击会弹「选择打开方式」，统一走这个包装
OPEN_FILE = os.path.join(INTEG, "tools", "hub", "open_file.bat")

# (快捷方式名, 目标, 参数, 工作目录, 图标, 备注)
SHORTCUTS = [
    # ── 日常入口 ──
    ("01 资源台（资产+任务+AI评价）",
     os.path.join(INTEG, "tools", "hub", "启动资源台.bat"), "", INTEG, GODOT,
     "美术资产库、任务看板、3D 骨架/运动查看、AI 评价。双击起本地服务并开浏览器。"),

    ("02 运行游戏",
     os.path.join(INTEG, "tools", "hub", "run_game.bat"), "", INTEG, GODOT,
     "直接运行游戏主场景（不开编辑器）。"),

    ("03 打开 Godot 编辑器",
     os.path.join(INTEG, "tools", "hub", "open_godot_editor.bat"), "", INTEG, GODOT,
     "在 Godot 编辑器里打开 integration 工程。"),

    # ── 校验与看板 ──
    ("04 全量校验（1618+ 断言）",
     os.path.join(INTEG, "tools", "hub", "run_check.bat"), "", INTEG, GODOT_CONSOLE,
     "跑 tools/check.sh：边界/契约 + 核心层 + 模块自测 + 集成 + 主场景冒烟 + 资产/文档/数值校验。"),

    ("05 协作看板",
     os.path.join(INTEG, "tools", "hub", "run_board.bat"), "", INTEG, GODOT_CONSOLE,
     "汇总节点、模块、兼容性、任务单、提案成一屏。"),

    # ── 仓库目录 ──
    ("06 integration 仓库（代码+资产）",
     INTEG, "", INTEG, "",
     "Godot 工程本体：模块、场景、assets/manifest.json、tools/。"),

    ("07 架构规划仓库（文档）",
     PLAN, "", PLAN, "",
     "全部规划文档：美术风格、资产清单、属性成长、UI 任务表、生态、运动互动、资产管线。"),

    ("08 game_source 源库（250M）",
     SRC, "", SRC, "",
     "资产源文件库：GLB 源、OBJ zip、Blender 生成脚本、缩略图。改模型必须来这里。"),

    # ── 资产管线 ──
    ("09 登记资产到 manifest（预览）",
     os.path.join(SRC, "run_register.bat"), "", SRC, "",
     "把 game_source 的 GLB 登记进 integration manifest。默认只预览不改文件；"
     "要写入在终端跑 python register_assets.py --apply。"),

    ("10 资产画廊（batch2 分类）",
     OPEN_FILE, os.path.join(SRC, "batch2", "batch2_gallery.html"), INTEG, "",
     "86 个模型的分类图片画廊（人物/地块/建筑/物品/特效/诡物）。"),

    ("11 batch1 批量 3D 预览",
     OPEN_FILE, os.path.join(SRC, "batch1", "batch1_viewer.html"), INTEG, "",
     "P0 第一批 11 个模型的离线 3D 预览，可播放动画。"),

    ("12 参考图箭塔预览",
     OPEN_FILE, os.path.join(SRC, "ref_tower", "ref_tower_preview.html"), INTEG, "",
     "参考图箭塔 4 个变体的六视角图片预览。"),

    # ── 文档 ──
    ("13 资产管线文档",
     OPEN_FILE, os.path.join(PLAN, "docs", "ASSET_PIPELINE.md"), INTEG, "",
     "game_source（源）→ integration（运行时）流程、可复现性、登记脚本、已知缺口。"),

    ("14 全量任务总表",
     OPEN_FILE, os.path.join(PLAN, "docs", "MASTER_TASKBOARD.md"), INTEG, "",
     "12 个工作包约 300 项任务，供子 AI 领取。"),

    ("15 第二轮任务表",
     OPEN_FILE, os.path.join(PLAN, "docs", "TASKBOARD_R2.md"), INTEG, "",
     "WP-13~20（动画/UI/互动/生态/建筑/资产/属性接线/打磨）+ AS-21~24。"),
]


def main():
    os.makedirs(FOLDER, exist_ok=True)
    made, failed = [], []

    for name, target, args, workdir, icon, desc in SHORTCUTS:
        lnk = os.path.join(FOLDER, name + ".lnk")
        # 目标是包装脚本时，检查它自己即可；否则检查目标本身
        probe = target if not args else args.split('"')[0]
        if not os.path.exists(probe):
            failed.append((name, probe))
            continue
        try:
            make_lnk(lnk, target, args=args, workdir=workdir,
                     icon=icon if icon and os.path.exists(icon) else "",
                     desc=desc)
            made.append(name)
        except Exception as e:  # noqa: BLE001
            failed.append((name, "%s (%s)" % (target, e)))

    print("文件夹: %s" % FOLDER)
    print("已创建 %d 个快捷方式:" % len(made))
    for n in made:
        print("  + " + n)
    if failed:
        print("\n失败 %d 个（目标不存在或写盘出错）:" % len(failed))
        for n, why in failed:
            print("  ! %s -> %s" % (n, why))

    # 附一份说明，避免以后忘了哪个是干嘛的
    readme = os.path.join(FOLDER, "说明.txt")
    with open(readme, "w", encoding="utf-8") as f:
        f.write("永夜项目工具\n")
        f.write("=" * 40 + "\n\n")
        f.write("三个库的关系：\n")
        f.write("  game_source（源：GLB 源、OBJ、Blender 脚本、缩略图）\n")
        f.write("    --register_assets.py--> integration/assets（运行时：GLB + manifest.json）\n")
        f.write("  架构规划（文档）\n\n")
        f.write("要点：改模型必须去 game_source，integration 里的 GLB 是产物会被覆盖。\n")
        f.write("game_source 只在本地，未推 GitHub（远程仓库是公开的，源库里有未授权小说）。\n\n")
        f.write("-" * 40 + "\n\n")
        for name, target, _a, _w, _i, desc in SHORTCUTS:
            f.write("■ %s\n" % name)
            f.write("  %s\n" % desc)
            f.write("  目标: %s\n\n" % target)
    print("\n说明文件: %s" % readme)


if __name__ == "__main__":
    main()
