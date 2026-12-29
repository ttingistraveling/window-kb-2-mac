"""Check the four intended USB keyboard modifier usages without changing macOS."""
import json
from pathlib import Path

entries = json.loads(Path(__file__).with_name("mapping.json").read_text())["UserKeyMapping"]
base = 0x700000000
pairs = [(e["HIDKeyboardModifierMappingSrc"] - base,
          e["HIDKeyboardModifierMappingDst"] - base) for e in entries]
assert sorted(pairs) == [(0xE2, 0xE3), (0xE3, 0xE2), (0xE4, 0xE6), (0xE6, 0xE7)]
print("modifier mapping passed")
