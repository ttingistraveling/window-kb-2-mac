"""Copy the built-in Mac function row to one matching external USB keyboard."""
import json
import plistlib
import sys
import time

from modifiers import ROW, USER, hid, pairs, snapshot

MATCH = {"VendorID": 7247, "ProductID": 99, "PrimaryUsagePage": 1,
         "PrimaryUsage": 6, "Transport": "USB"}


def native_row():
    records = plistlib.loads(hid("dump", "services", "-f", "xml"))["ServiceRecords"]
    for r in records:
        if not r.get("Built-In") or (r.get("PrimaryUsagePage"), r.get("PrimaryUsage")) != (1, 6):
            continue
        for f in r["ServiceFilterDebug"]:
            row = pairs(f.get("plugin", {}).get("FnFunctionUsageMap", []))
            if ROW <= row.keys():
                return {k: row[k] for k in sorted(ROW)}
    raise ValueError("没有找到完整的内置功能键配置")


def update(action):
    row = native_row()
    before = snapshot(MATCH)
    registry, location, system, current = before
    active = {k: v for k, v in current.items() if k in ROW}
    if ROW.intersection(system) or (active and active != row):
        raise ValueError("已有其他功能键映射，保留原设置")
    if action == "show":
        print("已映射" if active else "未映射", len(active), "个功能键")
        return
    wanted = {k: v for k, v in current.items() if k not in ROW}
    if action == "apply":
        wanted.update(row)
    if wanted == current:
        print("功能键配置已符合要求")
        return
    scoped = dict(MATCH, LocationID=location)
    payload = {USER: [{"HIDKeyboardModifierMappingSrc": k, "HIDKeyboardModifierMappingDst": v}
                      for k, v in wanted.items()]}
    if snapshot(scoped) != before:
        raise ValueError("键盘状态已变化，停止写入")
    hid("property", "--matching", json.dumps(scoped), "--set", json.dumps(payload))
    time.sleep(.15)
    if snapshot(scoped) != (registry, location, system, wanted):
        raise ValueError("系统未按预期应用功能键")
    print("已验证功能键映射，其他键位保持不变")


if __name__ == "__main__":
    if sys.argv[1:] not in (["show"], ["apply"], ["clear"]):
        sys.exit("Usage: function_keys.py show|apply|clear")
    try:
        update(sys.argv[1])
    except (ValueError, KeyError, OSError) as exc:
        sys.exit(str(exc))
