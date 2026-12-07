"""生成 Windows .lnk 快捷方式（不依赖 COM / pywin32）。

COM（WScript.Shell）在本机被安全策略拦截，pywin32 也没装，
所以直接按 MS-SHLLINK 规范拼二进制。格式参考：
https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-shllink

用法：
    from mklnk import make_lnk
    make_lnk(r"C:\\Users\\guo\\Desktop\\x.lnk",
             target=r"H:\\tools\\godot\\Godot.exe",
             args="--path H:\\game_self\\integration",
             workdir=r"H:\\game_self\\integration",
             icon=r"H:\\tools\\godot\\Godot.exe")
"""
import struct

# LinkFlags
HAS_LINK_TARGET_ID_LIST = 0x00000001
HAS_LINK_INFO = 0x00000002
HAS_NAME = 0x00000004
HAS_RELATIVE_PATH = 0x00000008
HAS_WORKING_DIR = 0x00000010
HAS_ARGUMENTS = 0x00000020
HAS_ICON_LOCATION = 0x00000040
IS_UNICODE = 0x00000080

# LinkInfoFlags
VOLUME_ID_AND_LOCAL_BASE_PATH = 0x00000001

DRIVE_FIXED = 3

# 固定的 LinkCLSID：00021401-0000-0000-C000-000000000046
LINK_CLSID = bytes.fromhex("0114020000000000c000000000000046")


def _string_data(text):
    """StringData：2 字节字符数 + UTF-16LE 字符串（不含结尾 NUL）。"""
    if not text:
        return b""
    enc = text.encode("utf-16-le")
    return struct.pack("<H", len(text)) + enc


def _volume_id(drive_letter):
    """VolumeID：固定盘 + 盘符标签。

    卷标必须是 ANSI（mbcs）编码。旧版误用 UTF-16 写成 H\\x00:\\x00\\，
    导致资源管理器解析 LinkInfo 失败、快捷方式打不开。
    """
    label = (drive_letter + ":\\").encode("mbcs") + b"\x00"
    # VolumeIDSize(4) DriveType(4) DriveSerialNumber(4) VolumeLabelOffset(4)
    header = struct.pack("<IIII", 16 + len(label), DRIVE_FIXED, 0, 16)
    return header + label


def _link_info(target):
    """LinkInfo：本地绝对路径（ANSI 版，最兼容）。"""
    if len(target) < 2 or target[1] != ":":
        raise ValueError("target 必须是绝对路径，如 H:\\path\\file.exe")

    drive = target[0].upper()
    base_path = target.encode("mbcs") + b"\x00"  # ANSI 以 NUL 结尾
    vol = _volume_id(drive)

    header_size = 0x1C  # 不含 Unicode 偏移字段的版本
    vol_off = header_size
    base_off = vol_off + len(vol)
    suffix_off = base_off + len(base_path)

    total = suffix_off + 1  # CommonPathSuffix 是一个空 NUL

    body = struct.pack(
        "<IIIIIII",
        total,                          # LinkInfoSize
        header_size,                    # LinkInfoHeaderSize
        VOLUME_ID_AND_LOCAL_BASE_PATH,  # LinkInfoFlags
        vol_off,                        # VolumeIDOffset
        base_off,                       # LocalBasePathOffset
        0,                              # CommonNetworkRelativeLinkOffset
        suffix_off,                     # CommonPathSuffixOffset
    )
    return body + vol + base_path + b"\x00"


def make_lnk(path, target, args="", workdir="", icon="", desc="", show=1):
    """写一个 .lnk 文件。

    target  目标文件（绝对路径）
    args    命令行参数
    workdir 工作目录
    icon    图标文件（绝对路径），留空则用 target 的图标
    desc    备注（鼠标悬停显示）
    show    1=正常窗口 3=最大化
    """
    flags = HAS_LINK_INFO | IS_UNICODE
    if workdir:
        flags |= HAS_WORKING_DIR
    if args:
        flags |= HAS_ARGUMENTS
    if icon:
        flags |= HAS_ICON_LOCATION
    if desc:
        flags |= HAS_NAME

    # Header：76 字节
    header = struct.pack("<I", 0x4C) + LINK_CLSID
    header += struct.pack("<I", flags)
    header += struct.pack("<I", 0x20)        # FileAttributes: FILE_ATTRIBUTE_ARCHIVE
    header += b"\x00" * 8                     # CreationTime
    header += b"\x00" * 8                     # AccessTime
    header += b"\x00" * 8                     # WriteTime
    header += struct.pack("<I", 0)            # FileSize
    header += struct.pack("<i", 0)            # IconIndex
    header += struct.pack("<I", show)         # ShowCommand
    header += struct.pack("<H", 0)            # HotKey
    header += struct.pack("<H", 0)            # Reserved
    header += struct.pack("<I", 0)            # Reserved2
    header += struct.pack("<I", 0)            # Reserved3
    assert len(header) == 76, len(header)

    out = header
    out += _link_info(target)
    # StringData 顺序固定：NAME, RELATIVE_PATH, WORKING_DIR, ARGUMENTS, ICON_LOCATION
    if desc:
        out += _string_data(desc)
    if workdir:
        out += _string_data(workdir)
    if args:
        out += _string_data(args)
    if icon:
        out += _string_data(icon)

    with open(path, "wb") as f:
        f.write(out)
    return path


if __name__ == "__main__":
    import sys
    if len(sys.argv) < 3:
        sys.exit("用法: python mklnk.py <输出.lnk> <目标> [参数] [工作目录] [图标]")
    print(make_lnk(sys.argv[1], sys.argv[2],
                   sys.argv[3] if len(sys.argv) > 3 else "",
                   sys.argv[4] if len(sys.argv) > 4 else "",
                   sys.argv[5] if len(sys.argv) > 5 else ""))
