"""Exercise the CLI logic without touching any keyboard."""
import json
import plistlib
import unittest
from contextlib import redirect_stdout
from io import StringIO
from unittest.mock import patch

import modifiers as m

MATCH = {"VendorID": 7247, "ProductID": 99, "PrimaryUsage": 6,
         "PrimaryUsagePage": 1, "Transport": "USB"}
GOAL = [{"Src": s, "Dst": d} for s, d in reversed(list(m.EXPECTED.items()))]
OTHER = [{"Src": 1, "Dst": 2}]


class GuardTests(unittest.TestCase):
    def setUp(self):
        self.layers = {m.SYSTEM: [], m.USER: []}
        self.device = dict(MATCH, IORegistryEntryID=42, LocationID=123, type="service")
        self.services = [self.device]
        self.writes = []
        self.ignore_write = False
        stub = patch.object(m, "hid", self.fake_hid)
        stub.start()
        self.addCleanup(stub.stop)

    def fake_hid(self, *args):
        if args[0] == "list":
            rows = self.services + [dict(self.device, type="device", IORegistryEntryID=43)]
            return b"\n".join(json.dumps(row).encode() for row in rows)
        if args[0] == "dump":
            record = {"IORegistryEntryID": 42, "Built-In": False,
                      "ServiceFilterDebug": [{"plugin": self.layers}]}
            return plistlib.dumps({"ServiceRecords": [record, dict(record, IORegistryEntryID=43)]})
        self.assertEqual(args[0], "property")
        self.assertEqual(json.loads(args[2]), dict(MATCH, LocationID=123))
        self.assertEqual(args[3], "--set")
        data = json.loads(args[4])
        self.writes.append(data)
        if not self.ignore_write:
            self.layers[m.USER] = [
                {"Src": k, "Dst": v} for k, v in
                m.pairs(data[m.USER], "HIDKeyboardModifierMapping").items()
            ]

    def invoke(self, command):
        with redirect_stdout(StringIO()):
            return m.run(MATCH, command)

    def test_apply_once(self):
        self.assertEqual(self.invoke("doctor"), 0)
        self.assertEqual(self.invoke("apply"), 0)
        self.assertEqual(self.invoke("apply"), 0)
        self.assertEqual(self.writes, [m.TARGET])

    def test_system_already_active(self):
        self.layers[m.SYSTEM] = GOAL
        for command in ("doctor", "apply", "clear"):
            self.assertEqual(self.invoke(command), 0)
        self.assertFalse(self.writes)

    def test_duplicate_needs_explicit_clear(self):
        self.layers.update({m.SYSTEM: GOAL, m.USER: GOAL})
        for command in ("doctor", "apply"):
            self.assertEqual(self.invoke(command), 1)
        self.assertFalse(self.writes)
        self.assertEqual(self.invoke("clear"), 0)
        self.assertEqual(self.writes, [{m.USER: []}])
        self.assertEqual(self.layers[m.SYSTEM], GOAL)

    def test_function_row_survives_modifier_changes(self):
        row = [{"Src": k, "Dst": 0xC000000E9} for k in sorted(m.ROW)]
        self.layers[m.USER] = row
        self.assertEqual(self.invoke("apply"), 0)
        self.assertEqual(m.pairs(self.layers[m.USER]), {**m.EXPECTED, **m.pairs(row)})
        self.layers[m.SYSTEM] = GOAL
        self.assertEqual(self.invoke("clear"), 0)
        self.assertEqual(self.layers[m.USER], row)
        self.assertEqual(self.invoke("doctor"), 0)

    def test_custom_maps_are_preserved(self):
        for system, user in [(OTHER, []), ([], OTHER), (GOAL, OTHER), (OTHER, GOAL)]:
            self.layers.update({m.SYSTEM: system, m.USER: user})
            for command in ("doctor", "apply", "clear"):
                self.assertEqual(self.invoke(command), 1)
        self.assertFalse(self.writes)

    def test_missing_or_ambiguous(self):
        for self.services in ([], [self.device, self.device]):
            with self.assertRaises(ValueError):
                self.invoke("apply")
        self.assertFalse(self.writes)

    def test_incomplete_dump(self):
        del self.layers[m.SYSTEM]
        with self.assertRaises(ValueError):
            self.invoke("apply")
        self.assertFalse(self.writes)

    def test_reconnected_before_write(self):
        with patch.object(m, "snapshot", side_effect=[(42, 123, {}, {}), (44, 123, {}, {})]):
            with self.assertRaises(ValueError):
                self.invoke("apply")
        self.assertFalse(self.writes)

    def test_verify_write(self):
        self.ignore_write = True
        with self.assertRaises(ValueError):
            self.invoke("apply")


if __name__ == "__main__":
    unittest.main()
