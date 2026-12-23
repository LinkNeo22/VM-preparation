import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[1] / "inventory.py"

class InventoryCliTests(unittest.TestCase):
    def run_cli(self, root, *args):
        return subprocess.run([sys.executable, str(SCRIPT), "--data-dir", str(root), *args],
                              text=True, capture_output=True, check=False)

    def test_add_list_update_show_remove(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            result = self.run_cli(root, "add", "--id", "vm-media", "--name", "Media",
                                  "--provider", "proxmox", "--vm-id", "104",
                                  "--profiles", "divertissement,reseau", "--address", "")
            self.assertEqual(result.returncode, 0, result.stderr)
            inventory = root / "inventory" / "vms.json"
            self.assertEqual(inventory.stat().st_mode & 0o777, 0o600)
            data = json.loads(inventory.read_text())
            self.assertEqual(data["vms"][0]["provider"], "proxmox")
            self.assertEqual(data["vms"][0]["address"], "")
            self.assertIn("vm-media", self.run_cli(root, "list").stdout)
            updated = self.run_cli(root, "update", "vm-media", "--status", "online")
            self.assertEqual(updated.returncode, 0, updated.stderr)
            self.assertIn('"status": "online"', self.run_cli(root, "show", "vm-media").stdout)
            self.assertEqual(self.run_cli(root, "remove", "vm-media").returncode, 2)
            removed = self.run_cli(root, "remove", "vm-media", "--confirm")
            self.assertEqual(removed.returncode, 0, removed.stderr)
            self.assertEqual(json.loads(inventory.read_text())["vms"], [])

    def test_provider_neutral_values_and_validation(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for provider in ("none", "vmware", "hyper-v", "libvirt", "virtualbox", "cloud", "other"):
                result = self.run_cli(root, "add", "--name", provider, "--provider", provider)
                self.assertEqual(result.returncode, 0, result.stderr)
            bad = self.run_cli(root, "add", "--name", "Bad", "--provider", "unknown")
            self.assertNotEqual(bad.returncode, 0)

if __name__ == "__main__":
    unittest.main()
