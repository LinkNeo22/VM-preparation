import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from render_unbound_config import render


class UnboundConfigTests(unittest.TestCase):
    def test_renders_detected_docker_and_lan_networks(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            template = root / "template.conf"
            output = root / "unbound.conf"
            template.write_text(
                "server:\\n"
                "  access-control: __DOCKER_BRIDGE_CIDR__ allow\\n"
                "#__LAN_ACCESS_CONTROL__\\n",
                encoding="utf-8",
            )
            render(template, output, "172.19.0.0/16", "192.168.10.24/24")
            result = output.read_text(encoding="utf-8")
            self.assertIn("172.19.0.0/16 allow", result)
            self.assertIn("192.168.10.0/24 allow", result)
            self.assertNotIn("__", result)

    def test_omits_lan_acl_when_bind_address_is_not_provided(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            template = root / "template.conf"
            output = root / "unbound.conf"
            template.write_text(
                "server:\\n"
                "  access-control: __DOCKER_BRIDGE_CIDR__ allow\\n"
                "#__LAN_ACCESS_CONTROL__\\n",
                encoding="utf-8",
            )
            render(template, output, "172.17.0.0/16")
            result = output.read_text(encoding="utf-8")
            self.assertIn("172.17.0.0/16 allow", result)
            self.assertNotIn("192.168.", result)
            self.assertNotIn("__", result)

    def test_rejects_non_private_networks(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            template = root / "template.conf"
            output = root / "unbound.conf"
            template.write_text("server:\\n", encoding="utf-8")
            with self.assertRaises(SystemExit):
                render(template, output, "8.8.8.0/24")
            with self.assertRaises(SystemExit):
                render(template, output, "172.17.0.0/16", "8.8.8.8/24")


if __name__ == "__main__":
    unittest.main()
