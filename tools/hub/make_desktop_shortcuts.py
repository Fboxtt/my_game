"""在桌面创建「永夜项目工具」文件夹，放入可直接双击的启动器。

为什么不用 .lnk：
本机 COM（WScript.Shell）被安全策略拦截，pywin32 也没装，
手写 MS-SHLLINK 二进制在中文路径下解析不可靠（实测打不开）。
.bat 是纯文本、行为确定，双击必开 —— 可靠优先于好看。

用法：
    python tools/hub/make_desktop_shortcuts.py
"""
import os

DESKTOP = os.path.join(os.environ.get("USERPROFILE", r"C:\Users\guo"), "Desktop")
FOLDER = os.path.join(DESKTOP, "永夜项目工具")

INTEG = r"H:\game_self\integration"
GODOT = r"H:\tools\godot\Godot_v4.5.1-stable_win64.exe"
OPEN_FILE = os.path.join(INTEG, "tools", "hub", "open_file.bat")

# (文件名, 备注, 内容行)
LAUNCHERS = [
    ("01 资源台（资产+任务+AI评价）.bat",
     "美术资产库、任务看板、3D 骨架/运动查看、AI 评价。双击起本地服务并开浏览器",
     ['@echo off',
      'REM Asset hub: asset library + task board + 3D viewer + AI review',
      'call "H:\\game_self\\integration\\tools\\hub\\启动资源台.bat"']),

    ("02 运行游戏.bat",
     "直接运行游戏主场景（不开编辑器）",
     ['@echo off',
      'REM Run the game directly (no editor).',
      'cd /d "H:\\game_self\\integration"',
      'start "" "%s" --path "H:\\game_self\\integration"' % GODOT]),

    ("03 打开 Godot 编辑器.bat",
     "在 Godot 编辑器里打开 integration 工程",
     ['@echo off',
      'REM Open the Godot EDITOR (-e).',
      'cd /d "H:\\game_self\\integration"',
      'start "" "%s" -e --path "H:\\game_self\\integration"' % GODOT]),

    ("04 全量校验.bat",
     "跑 tools/check.sh：边界/契约 + 核心 + 模块 + 集成 + 冒烟 + 资产/文档/数值",
     ['@echo off',
      'REM Full check. Needs bash (Git Bash).',
      'cd /d "H:\\game_self\\integration"',
      'bash tools/check.sh',
      'echo.',
      'pause']),

    ("05 协作看板.bat",
     "汇总节点、模块、兼容性、任务单、提案成一屏",
     ['@echo off',
      'REM Collaboration board. Needs bash (Git Bash).',
      'cd /d "H:\\game_self\\integration"',
      'bash tools/board.sh',
      'echo.',
      'pause']),

    ("06 打开 integration 仓库.bat",
     "Godot 工程本体：模块、场景、assets/manifest.json、tools/",
     ['@echo off',
      'start "" "H:\\game_self\\integration"']),

    ("07 打开 架构规划 仓库.bat",
     "全部规划文档：美术风格、资产清单、属性成长、UI 任务表、生态、运动互动、资产管线",
     ['@echo off',
      'start "" "H:\\game_self\\架构规划"']),

    ("08 打开 game_source 源库.bat",
     "资产源文件库：GLB 源、OBJ zip、Blender 生成脚本、缩略图。改模型必须来这里",
     ['@echo off',
      'start "" "H:\\game_source"']),

    ("09 登记资产到 manifest（预览）.bat",
     "把 game_source 的 GLB 登记进 integration manifest。默认只预览不改文件",
     ['@echo off',
      'call "H:\\game_source\\run_register.bat"']),

    ("10 资产画廊 batch2.bat",
     "86 个模型的分类图片画廊（人物/地块/建筑/物品/特效/诡物）",
     ['@echo off',
      'call "%s" "H:\\game_source\\batch2\\batch2_gallery.html"' % OPEN_FILE]),

    ("11 batch1 批量 3D 预览.bat",
     "P0 第一批 11 个模型的离线 3D 预览，可播放动画",
     ['@echo off',
      'call "%s" "H:\\game_source\\batch1\\batch1_viewer.html"' % OPEN_FILE]),

    ("12 参考图箭塔预览.bat",
     "参考图箭塔 4 个变体的六视角图片预览",
     ['@echo off',
      'call "%s" "H:\\game_source\\ref_tower\\ref_tower_preview.html"' % OPEN_FILE]),

    ("13 资产管线文档.bat",
     "game_source（源）→ integration（运行时）流程、可复现性、登记脚本、已知缺口",
     ['@echo off',
      'call "%s" "H:\\game_self\\架构规划\\docs\\ASSET_PIPELINE.md"' % OPEN_FILE]),

    ("14 全量任务总表.bat",
     "12 个工作包约 300 项任务，供子 AI 领取",
     ['@echo off',
      'call "%s" "H:\\game_self\\架构规划\\docs\\MASTER_TASKBOARD.md"' % OPEN_FILE]),

    ("15 第二轮任务表.bat",
     "WP-13~20（动画/UI/互动/生态/建筑/资产/属性接线/打磨）+ AS-21~24",
     ['@echo off',
      'call "%s" "H:\\game_self\\架构规划\\docs\\TASKBOARD_R2.md"' % OPEN_FILE]),
]


def main():
    os.makedirs(FOLDER, exist_ok=True)

    # 上一版打不开的 .lnk 不在这里删（沙箱的回收站操作会被拦截），
    # 只在说明里提示手动清理。生成 .bat 不受影响。
    leftover = [fn for fn in os.listdir(FOLDER) if fn.lower().endswith(".lnk")]

    made = []
    for name, desc, lines in LAUNCHERS:
        with open(os.path.join(FOLDER, name), "w", encoding="utf-8", newline="\r\n") as f:
            f.write("\n".join(lines) + "\n")
        made.append((name, desc))

    readme = os.path.join(FOLDER, "说明.txt")
    with open(readme, "w", encoding="utf-8") as f:
        f.write("永夜项目工具\n")
        f.write("=" * 44 + "\n\n")
        f.write("全部是 .bat 启动器，双击即用。\n")
        f.write("（本机无法创建 .lnk：COM 被安全策略拦截、pywin32 未装，\n")
        f.write("  手写 .lnk 二进制在中文路径下解析不可靠，故改用 .bat。）\n\n")
        f.write("三个库的关系：\n")
        f.write("  game_source（源：GLB 源、OBJ、Blender 脚本、缩略图）\n")
        f.write("    --register_assets.py--> integration/assets（运行时：GLB + manifest.json）\n")
        f.write("  架构规划（文档）\n\n")
        f.write("要点：改模型必须去 game_source，integration 里的 GLB 是产物会被覆盖。\n")
        f.write("game_source 只在本地，未推 GitHub（远程仓库是公开的，源库里有未授权小说）。\n\n")
        f.write("-" * 44 + "\n\n")
        for name, desc in made:
            f.write("■ %s\n" % name)
            f.write("  %s\n\n" % desc)

    print("文件夹: %s" % FOLDER)
    if leftover:
        print("注意：目录里还有 %d 个打不开的 .lnk，请手动删除：" % len(leftover))
        for fn in leftover:
            print("  - " + fn)
    print("已生成 %d 个启动器:" % len(made))
    for name, _ in made:
        print("  + " + name)
    print("\n说明文件: %s" % readme)


if __name__ == "__main__":
    main()
