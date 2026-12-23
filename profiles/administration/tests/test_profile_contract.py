import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]

class AdministrationProfileContractTests(unittest.TestCase):
    def read(self, relative):
        return (ROOT / relative).read_text(encoding="utf-8")

    def test_optional_services_are_not_selected_by_default(self):
        installer = self.read("profiles/administration/install.sh")
        self.assertIn('SERVICES="portainer"', installer)
        self.assertIn('MODE="prepare"', installer)
        self.assertIn('python3 "$COMMON_DIR/portainer-import.py" --directory "$latest"', installer)
        self.assertIn('Le mode direct requiert une session interactive', installer)

    def test_netbox_data_permissions_and_secret_guard(self):
        installer = self.read("profiles/administration/install.sh")
        compose = self.read("profiles/administration/stacks/netbox/compose.yaml")
        self.assertIn('chown root:root "$DATA_DIR/netbox/media"', installer)
        self.assertIn('chmod 0770 "$DATA_DIR/netbox/media"', installer)
        self.assertIn('NETBOX_DB_PASSWORD absent', installer)
        self.assertIn('user: "netbox:root"', compose)

    def test_netbox_port_conflict_uses_web_container_only(self):
        verifier = self.read("profiles/common/verify-target.py")
        self.assertIn('{"administration-netbox"} if service == "netbox"', verifier)
        self.assertIn('metadata.st_gid != 0', verifier)
        self.assertIn('metadata.st_mode & 0o020', verifier)

    def test_portainer_agent_discovery_is_non_installing_and_explicit(self):
        script = self.read("profiles/administration/portainer-agents.py")
        self.assertIn("EndpointCreationType", script)
        self.assertIn("TLSSkipVerify", script)
        self.assertIn("MAX_SCAN_ADDRESSES = 4096", script)
        self.assertIn("Fournir au moins un --network CIDR ou un --target explicite", script)
        self.assertIn("docker/info", script)

    def test_check_can_require_running_services(self):
        checker = self.read("profiles/administration/check.sh")
        self.assertIn("--require-running", checker)
        self.assertIn("docker inspect", checker)

if __name__ == "__main__":
    unittest.main()
