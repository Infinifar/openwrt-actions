#!/usr/bin/env python3
"""Check the narrow fresh-source OpenClash provider-path exception."""
import importlib.util
from pathlib import Path
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("provider_patch", ROOT / "scripts/patch-openclash-provider-path.py")
patcher = importlib.util.module_from_spec(spec)
spec.loader.exec_module(patcher)

EXEMPTION = 'procd_set_param group "nogroup"\nnft add rule inet fw4 openclash_output skgid == 65534 counter return\n'
SOURCE = "start_run_core\n" + EXEMPTION + patcher.ANCHOR + "\n"


class ProviderPathTests(unittest.TestCase):
    def test_owned_subscribe_exception_is_added_once(self):
        with tempfile.TemporaryDirectory(prefix="openclash-provider-path-") as folder:
            path = Path(folder) / "openclash"
            path.write_text(SOURCE)
            patcher.patch(path)
            result = path.read_text()
            self.assertIn("firmware: preserve direct Subscribe provider path", result)
            self.assertIn("provider_path_file=\"$CONFIG_FILE\"", result)
            self.assertIn("provider['path'].to_s == './proxy_provider/Subscribe.yaml'", result)
            with self.assertRaises(ValueError):
                patcher.patch(path)

    def test_anchor_drift_is_rejected(self):
        with tempfile.TemporaryDirectory(prefix="openclash-provider-path-") as folder:
            path = Path(folder) / "openclash"
            path.write_text(SOURCE.replace("Quick Start Mode", "Quick Start Changed"))
            with self.assertRaises(ValueError):
                patcher.patch(path)

    def test_missing_direct_output_exemption_is_rejected(self):
        with tempfile.TemporaryDirectory(prefix="openclash-provider-path-") as folder:
            path = Path(folder) / "openclash"
            path.write_text(SOURCE.replace("skgid == 65534 counter return", ""))
            with self.assertRaisesRegex(ValueError, "direct-output exemption"):
                patcher.patch(path)


if __name__ == "__main__":
    unittest.main()
