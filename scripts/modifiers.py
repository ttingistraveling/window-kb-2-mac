"""Guard the per-keyboard hidutil mapping against macOS modifier remaps."""
import json
import plistlib
import subprocess
import sys
from pathlib import Path

SYSTEM = "HIDKeyboardModifierMappingPairs"
USER = "UserKeyMapping"
TARGET = json.loads(Path(__file__).with_name("mapping.json").read_text())


def hid(*args):
    return subprocess.check_output(["/usr/bin/hidutil", *args], timeout=10)


def pairs(entries, prefix=""):
    if not isinstance(entries, list):
        raise ValueError("无法识别映射格式")
    result = {}
    for entry in entries:
        src, dst = entry[prefix + "Src"], entry[prefix + "Dst"]
        if type(src) is not int or type(dst) is not int or src in result:
            raise ValueError("键码无效或源键重复")
        result[src] = dst
    return result


EXPECTED = pairs(TARGET[USER], "HIDKeyboardModifierMapping")
ROW = set(range(0x70000003A, 0x700000046))


def snapshot(match):
    # A HID device and its keyboard service have different registry IDs.
    rows = hid("list", "--ndjson", "--matching", json.dumps(match)).splitlines()
    services = [s for s in map(json.loads, rows) if s["type"] == "service"]
    if len(services) != 1:
        raise ValueError(f"匹配到 {len(services)} 个键盘服务，请只连接一把目标键盘")
    device = services[0]
    if any(device[k] != v for k, v in match.items()):
        raise ValueError("设备信息与匹配条件不一致")
    records = plistlib.loads(hid("dump", "services", "-f", "xml"))["ServiceRecords"]
    # The property getter alone can return null for an active system map.
    filters = [f["plugin"] for r in records
               if r.get("IORegistryEntryID") == device["IORegistryEntryID"]
               and r.get("Built-In") is False
               for f in r["ServiceFilterDebug"] if SYSTEM in f.get("plugin", {})]
    if len(filters) != 1 or USER not in filters[0]:
        raise ValueError("无法确认两层映射，请检查设备连接和 hidutil 输出")
    return (device["IORegistryEntryID"], device["LocationID"],
            pairs(filters[0][SYSTEM]), pairs(filters[0][USER]))


def describe(mapping):
    if not mapping:
        return "空"
    return "与项目一致" if mapping == EXPECTED else "存在不同映射"


def run(match, command):
    if command == "show":
        print(hid("property", "--matching", json.dumps(match), "--get", USER).decode(), end="")
        return 0
    if command not in ("doctor", "apply", "clear"):
        raise ValueError("用法：modifiers.zsh [doctor|show|apply|clear]")
    before = snapshot(match)
    registry, location, system, current = before
    # Keep the F1–F12 row separate even when clearing duplicate modifiers.
    functions = {k: v for k, v in current.items() if k in ROW}
    user = {k: v for k, v in current.items() if k not in ROW}
    if functions:
        print(f"保留 {len(functions)} 个独立的功能键映射。")
    print(f"USB 键盘 {registry:#x}　系统修饰键：{describe(system)}　临时映射：{describe(user)}")
    if (user and user != EXPECTED) or (system and system != EXPECTED):
        print("映射冲突，已保留原配置。请先检查系统修饰键和 show 输出。")
        return 1
    if command == "clear":
        if not user:
            print("没有需要清除的临时映射。")
            return 0
        wanted = {}
    elif system and user:
        print("重复映射可能抵消 Alt 和 Win 的交换。请用 clear 清除临时层。")
        return 1
    elif system or user:
        print("已有一层目标映射，无需重复应用。")
        return 0
    elif command == "doctor":
        print("尚未映射。可运行 scripts/modifiers.zsh apply。")
        return 0
    else:
        wanted = EXPECTED

    wanted = {**wanted, **functions}
    payload = {USER: [{"HIDKeyboardModifierMappingSrc": k, "HIDKeyboardModifierMappingDst": v}
                      for k, v in wanted.items()]}
    scoped = dict(match, LocationID=location)
    if snapshot(scoped) != before:
        raise ValueError("写入前设备或映射已变化，已停止")
    hid("property", "--matching", json.dumps(scoped), "--set", json.dumps(payload))
    if snapshot(scoped) != (registry, location, system, wanted):
        raise ValueError("写入后状态与预期不符，请再次运行 doctor")
    print("临时映射已应用并验证。" if command == "apply" else "临时修饰键映射已清除，已核对系统层。")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(run(json.loads(sys.argv[1]), sys.argv[2] if len(sys.argv) > 2 else "show"))
    except (OSError, subprocess.SubprocessError, ValueError, TypeError, KeyError,
            plistlib.InvalidFileException) as exc:
        sys.exit(f"检查未完成：{exc}")
