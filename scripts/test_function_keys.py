"""Test function key setup with simulated HID services only."""
import json
import plistlib
import unittest
from contextlib import redirect_stdout
from io import StringIO
from unittest.mock import patch

import function_keys as fn
from modifiers import EXPECTED

ROW = {k: k + 100 for k in sorted(fn.ROW)}


class FunctionKeysTests(unittest.TestCase):
    def test_native_row_excludes_external_keyboard(self):
        def record(builtin, keys):
            entries = [dict(Src=k, Dst=v) for k, v in keys.items()]
            return dict({"Built-In": builtin}, PrimaryUsagePage=1, PrimaryUsage=6,
                        ServiceFilterDebug=[{"plugin": {"FnFunctionUsageMap": entries}}])

        for complete in (False, True):
            records = [record(False, {k: 0 for k in ROW}), record(True, ROW if complete else {})]
            with patch.object(fn, "hid", return_value=plistlib.dumps({"ServiceRecords": records})):
                if complete:
                    self.assertEqual(fn.native_row(), ROW)
                else:
                    with self.assertRaises(ValueError):
                        fn.native_row()

    @patch.object(fn, "native_row", return_value=ROW)
    @patch.object(fn, "snapshot")
    @patch.object(fn, "hid")
    def test_apply_and_clear_preserve_other_keys(self, hid, snapshot, native):
        with redirect_stdout(StringIO()), patch.object(fn.time, "sleep"):
            for action, before, after in [("apply", EXPECTED, {**EXPECTED, **ROW}),
                                          ("clear", {**EXPECTED, **ROW}, EXPECTED)]:
                snapshot.side_effect = [(1, 2, {}, before)] * 2 + [(1, 2, {}, after)]
                fn.update(action)
                payload = json.loads(hid.call_args[0][-1])
                self.assertEqual(fn.pairs(payload[fn.USER], "HIDKeyboardModifierMapping"), after)

    @patch.object(fn, "native_row", return_value=ROW)
    @patch.object(fn, "snapshot")
    @patch.object(fn, "hid")
    def test_no_writes_for_existing_or_conflicting_rows(self, hid, snapshot, native):
        with redirect_stdout(StringIO()):
            snapshot.return_value = (1, 2, EXPECTED, ROW)
            fn.update("apply")
            fn.update("show")
            for system, user in [(ROW, {}), ({}, {min(ROW): 1})]:
                snapshot.return_value = (1, 2, system, user)
                for action in ("apply", "clear"):
                    with self.assertRaises(ValueError):
                        fn.update(action)
        hid.assert_not_called()


if __name__ == "__main__":
    unittest.main()
