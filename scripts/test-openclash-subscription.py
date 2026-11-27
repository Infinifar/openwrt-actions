#!/usr/bin/env python3
"""Exercise subscription-to-provider synchronization without network access."""
import importlib.util
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
HELPER = ROOT / 'app_config/etc/openclash/custom/openclash_subscription_sync.rb'
spec = importlib.util.spec_from_file_location('subscription_patch', ROOT / 'scripts/patch-openclash-subscription.py')
patcher = importlib.util.module_from_spec(spec)
spec.loader.exec_module(patcher)


class SubscriptionTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='openclash-subscription-')
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        (self.root / 'config').mkdir()
        (self.root / 'proxy_provider').mkdir()
        self.profile = self.root / 'config/APP_Rule_Auto.yaml'
        self.profile.write_text('proxy-providers:\n  Subscribe:\n    type: file\n    path: ./proxy_provider/Subscribe.yaml\n')
        self.source = self.root / 'config/Subscribe.yaml'
        self.source.write_text('proxies:\n  - name: new-node\n    type: socks5\n    server: 127.0.0.1\n    port: 9\n')
        self.destination = self.root / 'proxy_provider/Subscribe.yaml'
        self.original = b'proxies: []\n'
        self.destination.write_bytes(self.original)
        self.destination.chmod(0o600)

    def run_helper(self, requested=''):
        return subprocess.run(['ruby', str(HELPER), str(self.profile), requested], capture_output=True, text=True, umask=0o077)

    def test_downloaded_bytes_reach_provider_without_rewriting_unchanged_data(self):
        self.destination.chmod(0o640)
        self.assertEqual(self.run_helper().returncode, 0)
        self.assertEqual(self.destination.read_bytes(), self.source.read_bytes())
        self.assertEqual(self.destination.stat().st_mode & 0o777, 0o640)
        before = self.destination.stat()
        self.assertEqual(self.run_helper('Subscribe').returncode, 0)
        self.assertEqual(self.destination.stat().st_ino, before.st_ino)
        self.assertEqual(self.destination.stat().st_mtime_ns, before.st_mtime_ns)

    def test_empty_or_invalid_subscription_preserves_previous_provider(self):
        for content in ('proxies: []\n', 'proxies: [{name: x}, {name: x}]\n', 'proxies: [7]\n', 'proxies: [malformed'):
            with self.subTest(content=content):
                self.source.write_text(content)
                self.assertNotEqual(self.run_helper().returncode, 0)
                self.assertEqual(self.destination.read_bytes(), self.original)

    def test_other_subscriptions_and_custom_providers_are_untouched(self):
        self.assertEqual(self.run_helper('Other').returncode, 0)
        self.assertEqual(self.destination.read_bytes(), self.original)
        self.profile.write_text(self.profile.read_text().replace('type: file', 'type: http'))
        self.assertEqual(self.run_helper().returncode, 0)
        self.assertEqual(self.destination.read_bytes(), self.original)

    def test_symbolic_link_destination_is_rejected(self):
        self.destination.unlink()
        self.destination.symlink_to(self.source)
        self.assertNotEqual(self.run_helper().returncode, 0)

    def test_unchanged_download_path_runs_sync_and_propagates_failure(self):
        script = self.root / 'openclash.sh'
        script.write_text('''#!/bin/sh
exit_code=0
restart=0
CONFIG_PATH="$1"
LOG_FILE="$2"
set -- Subscribe
config_foreach() { :; }
dec_job_counter_and_restart() { :; }
LOG_ERROR() { :; }
''' + patcher.ANCHOR + '\nexit "$exit_code"\n')
        patcher.patch(script)
        script.write_text(script.read_text().replace('/etc/openclash/custom/openclash_subscription_sync.rb', str(HELPER)))
        log = self.root / 'log'
        self.assertEqual(subprocess.run(['sh', str(script), str(self.profile), str(log)]).returncode, 0)
        self.assertEqual(self.destination.read_bytes(), self.source.read_bytes())
        self.source.write_text('proxies: []\n')
        self.assertNotEqual(subprocess.run(['sh', str(script), str(self.profile), str(log)]).returncode, 0)

    def test_fresh_upstream_contract_is_required(self):
        for content in ('not the expected callback', patcher.ANCHOR + '\n' + patcher.ANCHOR):
            script = self.root / 'upstream.sh'
            script.write_text(content)
            with self.assertRaises(ValueError):
                patcher.patch(script)
            self.assertEqual(script.read_text(), content)


if __name__ == '__main__':
    unittest.main()
