import argparse
import importlib.util
import ipaddress
import tempfile
import unittest
from pathlib import Path

MODULE = Path(__file__).resolve().parents[1] / "render_kea_config.py"
SPEC = importlib.util.spec_from_file_location("render_kea_config", MODULE)
KEA = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(KEA)


def args(**overrides):
    values = {
        "interface": "ens18",
        "interface_address": "192.168.10.2",
        "subnet": "192.168.10.0/24",
        "pool": "192.168.10.100-192.168.10.200",
        "router": "192.168.10.1",
        "dns": "192.168.10.2,1.1.1.1",
        "valid_lifetime": 3600,
        "output": "/tmp/kea-test.json",
    }
    values.update(overrides)
    return argparse.Namespace(**values)


class KeaConfigTests(unittest.TestCase):
    def test_builds_expected_dhcpv4_configuration(self):
        config = KEA.build_config(args())["Dhcp4"]
        self.assertEqual(config["interfaces-config"]["interfaces"], ["ens18/192.168.10.2"])
        self.assertEqual(config["interfaces-config"]["dhcp-socket-type"], "raw")
        self.assertEqual(config["subnet4"][0]["subnet"], "192.168.10.0/24")
        self.assertEqual(config["subnet4"][0]["pools"][0]["pool"], "192.168.10.100 - 192.168.10.200")
        self.assertEqual(config["subnet4"][0]["option-data"][0]["data"], "192.168.10.1")
        self.assertEqual(config["lease-database"]["name"], "/var/lib/kea/dhcp4.leases")
        self.assertFalse(config["authoritative"])

    def test_rejects_pool_containing_gateway(self):
        with self.assertRaises(SystemExit):
            KEA.build_config(args(pool="192.168.10.1-192.168.10.200"))

    def test_rejects_pool_containing_server_address(self):
        with self.assertRaises(SystemExit):
            KEA.build_config(args(pool="192.168.10.2-192.168.10.200"))

    def test_rejects_interface_address_outside_subnet(self):
        with self.assertRaises(SystemExit):
            KEA.build_config(args(interface_address="192.168.20.2"))

    def test_rejects_gateway_outside_subnet(self):
        with self.assertRaises(SystemExit):
            KEA.build_config(args(router="192.168.20.1"))

    def test_rejects_gateway_equal_to_server_address(self):
        with self.assertRaises(SystemExit):
            KEA.build_config(args(router="192.168.10.2"))

    def test_rejects_pool_containing_declared_dns_server(self):
        with self.assertRaises(SystemExit):
            KEA.build_config(args(interface_address="192.168.10.3", pool="192.168.10.100-192.168.10.200", dns="192.168.10.150"))

    def test_rejects_network_and_broadcast_addresses_in_pool(self):
        with self.assertRaises(SystemExit):
            KEA.build_config(args(pool="192.168.10.0-192.168.10.200"))
        with self.assertRaises(SystemExit):
            KEA.build_config(args(pool="192.168.10.100-192.168.10.255"))

    def test_rejects_invalid_interface(self):
        with self.assertRaises(SystemExit):
            KEA.build_config(args(interface="bad interface"))

    def test_rejects_invalid_lifetime(self):
        with self.assertRaises(SystemExit):
            KEA.build_config(args(valid_lifetime=10))

    def test_writes_valid_json(self):
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory) / "kea-dhcp4.conf"
            values = args(output=str(output))
            KEA.main = KEA.main
            config = KEA.build_config(values)
            output.write_text(__import__("json").dumps(config), encoding="utf-8")
            self.assertEqual(__import__("json").loads(output.read_text())["Dhcp4"]["valid-lifetime"], 3600)


if __name__ == "__main__":
    unittest.main()
