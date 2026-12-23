import json, sys, tempfile, unittest, zipfile
from pathlib import Path
from unittest.mock import patch
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import deployment

class DeploymentTests(unittest.TestCase):
    def test_env_parser_preserves_values(self):
        with tempfile.TemporaryDirectory() as tmp:
            p = Path(tmp) / ".env"
            p.write_text('A="hello world"\nB=value\n# ignored\n')
            self.assertEqual(deployment.parse_env(p), {"A":"hello world","B":"value"})

    def test_prepare_generates_five_stacks_without_portainer(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data = root / "data"
            (data / "stacks").mkdir(parents=True)
            services = ["jellyfin","navidrome","audiobookshelf","kavita","immich"]
            variables = {
                "jellyfin":"JELLYFIN_IMAGE",
                "navidrome":"NAVIDROME_IMAGE",
                "audiobookshelf":"AUDIOBOOKSHELF_IMAGE",
                "kavita":"KAVITA_IMAGE",
                "immich":"DB_PASSWORD"
            }
            env_lines = ["DATA_DIR=/srv/appdata","DB_PASSWORD=generated-secret"]
            for service, variable in variables.items():
                folder = data / "stacks" / service
                folder.mkdir()
                compose = "services:\n  app:\n    image: ${" + variable + "}\n    volumes:\n      - /srv/media/" + service + ":/library\n"
                if service == "immich":
                    compose += "    healthcheck:\n      test: [CMD-SHELL, pg_isready -d " + "$" * 2 + "{POSTGRES_DB} -U " + "$" * 2 + "{POSTGRES_USER}]\n"
                (folder / "compose.yaml").write_text(compose)
                if variable != "DB_PASSWORD":
                    env_lines.append(f"{variable}=example/image:1")
            (data / ".env").write_text("\n".join(env_lines) + "\n")
            Args = type("Args", (), {
                "data_dir": str(data),
                "profile": "divertissement",
                "services": ",".join(services)
            })
            identity = {"vm_name":"vm-test","docker_engine_id":"engine-test","machine_id_sha256":"machine-test"}
            with patch.object(deployment, "engine_identity", return_value=identity):
                bundle = deployment.prepare(Args)
            manifest = json.loads((bundle / "manifest.json").read_text())
            self.assertEqual(len(manifest["applications"]), 5)
            self.assertIn("/srv/media/jellyfin", json.dumps(manifest["applications"][0]["storage_paths"]))
            self.assertEqual({app["service"] for app in manifest["applications"]}, set(services))
            immich = next(app for app in manifest["applications"] if app["service"] == "immich")
            self.assertNotIn("POSTGRES_DB", immich["environment_variables"])
            self.assertNotIn("POSTGRES_USER", immich["environment_variables"])
            for service in services:
                self.assertTrue((bundle / service / "compose.yaml").is_file())
                self.assertTrue((bundle / service / "stack.env").is_file())
            self.assertEqual((bundle / "immich" / "stack.env").stat().st_mode & 0o777, 0o600)

    def test_prepare_network_dns_stack(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data = root / "data"
            folder = data / "stacks" / "adguardhome"
            folder.mkdir(parents=True)
            (data / ".env").write_text(f"DATA_DIR={data}\nBIND_ADDRESS=\n")
            compose = (
                'services:\n  adguardhome:\n    container_name: reseau-adguardhome\n'
                '    image: adguard/adguardhome:v1.0.3\n'
                '    volumes:\n      - ${DATA_DIR:?required}/adguardhome/conf:/opt/adguardhome/conf\n'
                '    ports:\n      - "${BIND_ADDRESS:+${BIND_ADDRESS}:}53:53/tcp"\n'
            )
            (folder / "compose.yaml").write_text(compose)
            Args = type("Args", (), {
                "data_dir": str(data), "profile": "reseau", "services": "adguardhome"
            })
            identity = {"vm_name":"vm-network","docker_engine_id":"engine-network","machine_id_sha256":"machine-network"}
            with patch.object(deployment, "engine_identity", return_value=identity):
                bundle = deployment.prepare(Args)
            manifest = json.loads((bundle / "manifest.json").read_text())
            self.assertEqual(manifest["profile"], "reseau")
            self.assertEqual(manifest["applications"][0]["stack_name"], "reseau-adguardhome")
            self.assertIn(str(data), json.dumps(manifest["applications"][0]["storage_paths"]))
            self.assertTrue((bundle / "adguardhome" / "compose.yaml").is_file())
            self.assertTrue((bundle / "adguardhome" / "stack.env").is_file())

    def test_prepare_network_reverse_proxy_with_optional_compose_default(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data = root / "data"
            folder = data / "stacks" / "nginx-proxy-manager"
            folder.mkdir(parents=True)
            (data / ".env").write_text(f"DATA_DIR={data}\nBIND_ADDRESS=\n")
            compose = (
                'services:\n  app:\n    image: jc21/nginx-proxy-manager:2.17.1\n'
                '    environment:\n      TZ: ${TZ:-Etc/UTC}\n'
                '    volumes:\n      - ${DATA_DIR:?required}/nginx-proxy-manager/data:/data\n'
            )
            (folder / "compose.yaml").write_text(compose)
            Args = type("Args", (), {
                "data_dir": str(data), "profile": "reseau", "services": "nginx-proxy-manager"
            })
            identity = {"vm_name":"vm-network","docker_engine_id":"engine-network","machine_id_sha256":"machine-network"}
            with patch.object(deployment, "engine_identity", return_value=identity):
                bundle = deployment.prepare(Args)
            manifest = json.loads((bundle / "manifest.json").read_text())
            app = manifest["applications"][0]
            self.assertEqual(app["service"], "nginx-proxy-manager")
            self.assertNotIn("TZ", app["environment_variables"])
            self.assertIn(str(data / "nginx-proxy-manager" / "data"), json.dumps(app["storage_paths"]))

    def test_prepare_network_unbound_tracks_config_files(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data = root / "data"
            stack = data / "stacks" / "unbound"
            config = data / "unbound" / "conf"
            state = data / "unbound" / "state"
            stack.mkdir(parents=True)
            config.mkdir(parents=True)
            state.mkdir(parents=True)
            (data / ".env").write_text(f"DATA_DIR={data}\nBIND_ADDRESS=\n")
            (config / "unbound.conf").write_text("server:\n  port: 53\n")
            (state / "root.key").write_text(". IN DS 38696 8 2 example\n")
            compose = (
                "services:\n  unbound:\n    image: 11notes/unbound:1.26.2\n"
                "    container_name: reseau-unbound\n    volumes:\n"
                "      - ${DATA_DIR:?required}/unbound/conf/unbound.conf:/unbound/etc/default.conf:ro\n"
                "      - ${DATA_DIR:?required}/unbound/state:/unbound/state\n"
                "    ports:\n      - \"${BIND_ADDRESS:+${BIND_ADDRESS}:}5335:53/udp\"\n"
            )
            (stack / "compose.yaml").write_text(compose)
            Args = type("Args", (), {
                "data_dir": str(data), "profile": "reseau", "services": "unbound"
            })
            identity = {"vm_name":"vm-network","docker_engine_id":"engine-network","machine_id_sha256":"machine-network"}
            with patch.object(deployment, "engine_identity", return_value=identity):
                bundle = deployment.prepare(Args)
            manifest = json.loads((bundle / "manifest.json").read_text())
            app = manifest["applications"][0]
            self.assertEqual(app["stack_name"], "reseau-unbound")
            self.assertIn(str(config / "unbound.conf"), json.dumps(app["storage_files"]))
            self.assertIn(str(state), json.dumps(app["storage_paths"]))
            self.assertTrue((bundle / "unbound" / "stack.env").is_file())

    def test_prepare_network_kea_tracks_config_and_lease_storage(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data = root / "data"
            stack = data / "stacks" / "kea"
            config_dir = data / "kea" / "conf"
            leases = data / "kea" / "leases"
            stack.mkdir(parents=True)
            config_dir.mkdir(parents=True)
            leases.mkdir(parents=True)
            (data / ".env").write_text(f"DATA_DIR={data}\nBIND_ADDRESS=\n")
            config_file = config_dir / "kea-dhcp4.conf"
            config_file.write_text('{"Dhcp4": {}}\n')
            compose = (
                "services:\n  kea:\n    image: docker.cloudsmith.io/isc/docker/kea-dhcp4:3.2.1\n"
                "    container_name: reseau-kea\n    network_mode: host\n    volumes:\n"
                "      - \${DATA_DIR}/kea/conf/kea-dhcp4.conf:/etc/kea/kea-dhcp4.conf:ro\n"
                "      - \${DATA_DIR}/kea/leases:/var/lib/kea\n"
            )
            (stack / "compose.yaml").write_text(compose)
            Args = type("Args", (), {
                "data_dir": str(data), "profile": "reseau", "services": "kea"
            })
            identity = {"vm_name":"vm-network","docker_engine_id":"engine-network","machine_id_sha256":"machine-network"}
            with patch.object(deployment, "engine_identity", return_value=identity):
                bundle = deployment.prepare(Args)
            manifest = json.loads((bundle / "manifest.json").read_text())
            app = manifest["applications"][0]
            self.assertEqual(app["service"], "kea")
            self.assertIn(str(config_file), json.dumps(app["storage_files"]))
            self.assertIn(str(leases), json.dumps(app["storage_paths"]))
            self.assertIn("deployment_warnings", manifest)

    def test_profile_prepare_exits_before_any_app_deployment(self):
        install = (Path(__file__).resolve().parents[2] / "divertissement" / "install.sh").read_text()
        prepare_branch = install.index('if [[ "$MODE" == "prepare" ]]; then')
        app_deploy = install.index('python3 "$COMMON_DIR/portainer-import.py"')
        self.assertLess(prepare_branch, app_deploy)
        self.assertNotIn("docker compose up", install)
        self.assertNotIn("docker-compose up", install)

    def test_prepare_is_default_even_when_portainer_is_configured(self):
        install = (Path(__file__).resolve().parents[2] / "divertissement" / "install.sh").read_text()
        self.assertIn('if [[ -z "$MODE" ]]; then MODE=prepare; fi', install)
        self.assertNotIn('if [[ -n "$PORTAINER_URL" && -n "$ENDPOINT_ID" ]]; then MODE=direct', install)
        self.assertIn('portainer-import.py', install)
        self.assertNotIn('bash "$SCRIPT_DIR/portainer.sh"', install)

    def test_export_excludes_secret_stack_env(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root/"app").mkdir()
            (root/"app/compose.yaml").write_text("services: {}\n")
            (root/"app/stack.env.example").write_text("PASSWORD=<SECRET_REQUIRED>\n")
            (root/"app/stack.env").write_text("PASSWORD=not-exported\n")
            manifest = {"manifest_version":1,"applications":[{"compose":"app/compose.yaml","stack_env":"app/stack.env","stack_env_example":"app/stack.env.example"}]}
            (root/"manifest.json").write_text(json.dumps(manifest))
            (root/"target-verification.json").write_text("{}")
            out = root/"export.zip"
            class Args: directory=str(root); output=str(out)
            deployment.export_bundle(Args)
            with zipfile.ZipFile(out) as z:
                self.assertIn("app/stack.env", z.namelist())
                self.assertNotIn(b"not-exported", z.read("app/stack.env"))
                self.assertIn(b"<SECRET_REQUIRED>", z.read("app/stack.env"))
                self.assertIn("target-verification.json", z.namelist())

if __name__ == "__main__":
    unittest.main()
