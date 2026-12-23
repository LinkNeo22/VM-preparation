import json
import sys
import unittest
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
import hypervisor_connectors as connectors


class HypervisorConnectorTests(unittest.TestCase):
    def test_https_is_mandatory(self):
        for value in ("http://host", "https://user:pass@host", "https://host/path?token=x"):
            with self.subTest(value=value), self.assertRaises(connectors.InventoryError):
                connectors.https_url(value)

    def test_proxmox_maps_qemu_and_lxc(self):
        class FakeApi:
            base_url = "https://pve.example.invalid"
            def __init__(self, *args, **kwargs): pass
            def request(self, path, **kwargs):
                if path == "/api2/json/nodes": return {"data": [{"node": "pve01"}]}
                if path.endswith("/qemu"): return {"data": [{"vmid": 101, "name": "media", "status": "running", "cpus": 4}]}
                if path.endswith("/lxc"): return {"data": [{"vmid": 102, "name": "dns", "status": "stopped"}]}
                raise AssertionError(path)
        args = type("Args", (), {"url": "https://pve.example.invalid", "token_id": "admin@pam!inventory", "ca_cert": None})()
        with patch.object(connectors, "JsonApi", FakeApi), patch.object(connectors.getpass, "getpass", return_value="secret"):
            result = connectors.discover_proxmox(args)
        self.assertEqual(len(result["vms"]), 2)
        self.assertEqual(result["vms"][0]["vm_id"], "qemu:101")
        self.assertEqual(result["vms"][1]["kind"], "container")
        self.assertEqual(result["vms"][1]["status"], "offline")

    def test_vmware_session_is_closed_after_inventory_read(self):
        calls = []
        class FakeApi:
            base_url = "https://vc.example.invalid"
            headers = {}
            def __init__(self, *args, **kwargs): pass
            def request(self, path, method="GET", headers=None):
                calls.append((path, method))
                if path == "/api/session" and method == "POST": return "temporary-session"
                if path == "/api/vcenter/vm": return []
                if path == "/api/session" and method == "DELETE": return None
                raise AssertionError((path, method))
        args = type("Args", (), {"url": "https://vc.example.invalid", "username": "readonly", "ca_cert": None})()
        with patch.object(connectors, "JsonApi", FakeApi), patch.object(connectors.getpass, "getpass", return_value="password"):
            result = connectors.discover_vmware(args)
        self.assertEqual(result["vms"], [])
        self.assertIn(("/api/session", "DELETE"), calls)

    def test_import_preserves_manual_fields(self):
        inventory = {"schema_version": 1, "vms": [{
            "id": "manual-1", "name": "Old", "provider": "vmware", "hypervisor": "https://vc.invalid",
            "hypervisor_node": "esx01", "vm_id": "vm-123", "address": "10.0.0.10",
            "role": "database", "profiles": ["administration"], "tags": ["critical"], "notes": "manual"
        }]}
        export = {"schema_version": 1, "provider": "vmware", "hypervisor": "https://vc.invalid",
                  "discovered_at": "2026-01-01T00:00:00Z", "vms": [
                      {"vm_id": "vm-123", "name": "New", "status": "online", "hypervisor_node": "esx02"},
                      {"vm_id": "vm-456", "name": "New VM", "status": "offline"}]}
        added, updated = connectors.merge_export(inventory, export)
        self.assertEqual((added, updated), (1, 1))
        self.assertEqual(inventory["vms"][0]["name"], "New")
        self.assertEqual(inventory["vms"][0]["address"], "10.0.0.10")
        self.assertEqual(inventory["vms"][0]["role"], "database")
        self.assertEqual(inventory["vms"][0]["profiles"], ["administration"])
        self.assertEqual(inventory["vms"][0]["notes"], "manual")

    def test_import_attaches_to_manual_provider_and_vm_id_without_hypervisor(self):
        inventory = {"schema_version": 1, "vms": [{
            "id": "manual-vm", "name": "Manual", "provider": "proxmox",
            "vm_id": "qemu:42", "hypervisor_node": "pve01", "address": "192.0.2.42",
            "role": "media", "profiles": ["divertissement"], "tags": [], "notes": ""
        }]}
        export = {"schema_version": 1, "provider": "proxmox", "hypervisor": "https://pve.invalid",
                  "vms": [{"vm_id": "qemu:42", "name": "Media VM", "status": "online"}]}
        added, updated = connectors.merge_export(inventory, export)
        self.assertEqual((added, updated), (0, 1))
        self.assertEqual(len(inventory["vms"]), 1)
        self.assertEqual(inventory["vms"][0]["hypervisor"], "https://pve.invalid")
        self.assertEqual(inventory["vms"][0]["address"], "192.0.2.42")
        self.assertEqual(inventory["vms"][0]["profiles"], ["divertissement"])

    def test_duplicate_source_ids_are_rejected_without_mutation(self):
        inventory = {"schema_version": 1, "vms": []}
        export = {"schema_version": 1, "provider": "proxmox", "hypervisor": "https://pve.invalid",
                  "vms": [{"vm_id": "qemu:1", "name": "one"}, {"vm_id": "qemu:1", "name": "duplicate"}]}
        before = json.dumps(inventory)
        with self.assertRaises(connectors.InventoryError):
            connectors.merge_export(inventory, export)
        self.assertEqual(json.dumps(inventory), before)


if __name__ == "__main__":
    unittest.main()
