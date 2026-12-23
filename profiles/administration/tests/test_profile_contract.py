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
        self.assertIn('(metadata.st_mode & 0o030) != 0o030', verifier)

    def test_check_can_require_running_services(self):
        checker = self.read("profiles/administration/check.sh")
        self.assertIn("--require-running", checker)
        self.assertIn("docker inspect", checker)
        self.assertIn("state=", checker)
        self.assertIn("running", checker)

    def test_remote_agent_is_explicit_bootstrap_and_uses_local_standards(self):
        installer = self.read("profiles/administration/agent/install.sh")
        compose = self.read("profiles/administration/agent/compose.yaml")
        self.assertIn('PROFILES_DIR="$(cd -- "$SCRIPT_DIR/../.." && pwd)"', installer)
        self.assertIn('STANDARDS_SCRIPT="$PROFILES_DIR/standards/prepare-vm-debian.sh"', installer)
        self.assertIn("if (( INSTALL_AGENT )); then", installer)
        self.assertIn("docker compose --project-name vm-preparation-portainer-agent", installer)
        self.assertIn("docker info --format", installer)
        self.assertIn("/var/run/docker.sock:/var/run/docker.sock", compose)
        self.assertIn("/var/lib/docker/volumes", compose)
        self.assertNotIn("- /:/host", compose)

    def test_agent_check_and_docs_describe_manual_enrollment(self):
        checker = self.read("profiles/administration/agent/check.sh")
        docs = self.read("profiles/administration/agent/README.md")
        self.assertIn("docker inspect", checker)
        self.assertIn("Environments → Add environment", docs)
        self.assertIn("72 heures", docs)
        self.assertIn("<PORT_AGENT>", docs)
        self.assertIn("--port", docs)
        self.assertIn("ne modifie pas le pare-feu", docs)

    def test_netbox_backup_restarts_web_and_worker(self):
        docs = self.read("profiles/administration/README.md")
        self.assertIn("trap restart_netbox EXIT", docs)
        self.assertIn("docker start administration-netbox administration-netbox-worker", docs)

    def test_portainer_bootstrap_state_survives_reconfiguration(self):
        installer = self.read("profiles/administration/install.sh")
        checker = self.read("profiles/administration/check.sh")
        self.assertIn("PORTAINER_EXPECT_RUNNING", installer)
        self.assertIn("|| true)", installer)
        self.assertIn("PORTAINER_EXPECT_RUNNING", checker)
        self.assertIn('ROOT_DIR="$(cd -- "$SCRIPT_DIR/.." && pwd)"', installer)
        self.assertIn("running", checker)

if __name__ == "__main__":
    unittest.main()
