import hashlib, importlib.util, json, sys, tempfile, unittest
from pathlib import Path
from unittest.mock import patch

COMMON = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(COMMON))
spec = importlib.util.spec_from_file_location("portainer_import", COMMON / "portainer-import.py")
portainer_import = importlib.util.module_from_spec(spec)
spec.loader.exec_module(portainer_import)

class ImportSimulationTests(unittest.TestCase):
    def make_bundle(self, secret=True):
        temp = tempfile.TemporaryDirectory()
        root = Path(temp.name)
        (root / "app").mkdir()
        compose = "services:\n  app:\n    image: example/app:1\n    container_name: app-container\n    volumes:\n      - ${DATA_DIR}/config:/config\n"
        (root / "app/compose.yaml").write_text(compose)
        value = "<SECRET_REQUIRED>" if secret else "safe-value"
        (root / "app/stack.env").write_text(f"DB_PASSWORD={value}\nDATA_DIR=/srv/appdata\n")
        manifest = {
            "manifest_version": 1,
            "profile": "test",
            "target": {"vm_name":"target-vm","docker_engine_id":"engine-123","machine_id_sha256":"machine-hash"},
            "applications": [{
                "service":"app","stack_name":"test-app","compose":"app/compose.yaml",
                "stack_env":"app/stack.env","compose_sha256":hashlib.sha256(compose.encode()).hexdigest(),
                "environment_variables":["DB_PASSWORD","DATA_DIR"],"secret_variables":["DB_PASSWORD"],"storage_paths":{"DATA_DIR":"/srv/appdata"}
            }]
        }
        manifest_path = root / "manifest.json"
        manifest_path.write_text(json.dumps(manifest))
        proof = dict(manifest["target"])
        proof.update({"checks_passed":True,"manifest_sha256":hashlib.sha256(manifest_path.read_bytes()).hexdigest()})
        (root / "target-verification.json").write_text(json.dumps(proof))
        return temp, root

    def test_refuses_wrong_docker_engine(self):
        temp, root = self.make_bundle()
        try:
            responses = [
                [{"Id":7,"Name":"target-vm","Status":1,"Type":2}],
                {"ID":"different-engine","Name":"target-vm","Swarm":{"LocalNodeState":"inactive"}}
            ]
            with patch.object(sys, "argv", ["portainer-import.py","--directory",str(root),"--url","https://portainer.invalid"]), \
                 patch.object(portainer_import, "request", side_effect=responses), \
                 patch.object(portainer_import.getpass, "getpass", return_value="api-token"), \
                 patch("builtins.input", return_value="7"):
                with self.assertRaises(SystemExit):
                    portainer_import.main()
        finally:
            temp.cleanup()

    def test_refuses_existing_stack(self):
        temp, root = self.make_bundle()
        try:
            responses = [
                [{"Id":7,"Name":"target-vm","Status":1,"Type":2}],
                {"ID":"engine-123","Name":"target-vm","Swarm":{"LocalNodeState":"inactive"}},
                [{"Name":"test-app","EndpointId":7}]
            ]
            with patch.object(sys, "argv", ["portainer-import.py","--directory",str(root),"--url","https://portainer.invalid"]), \
                 patch.object(portainer_import, "request", side_effect=responses), \
                 patch.object(portainer_import.getpass, "getpass", return_value="api-token"), \
                 patch("builtins.input", return_value="7"):
                with self.assertRaises(SystemExit):
                    portainer_import.main()
        finally:
            temp.cleanup()

    def test_refuses_modified_compose(self):
        temp, root = self.make_bundle()
        try:
            (root / "app/compose.yaml").write_text("services: {}\n")
            responses = [
                [{"Id":7,"Name":"target-vm","Status":1,"Type":2}],
                {"ID":"engine-123","Name":"target-vm","Swarm":{"LocalNodeState":"inactive"}},
                []
            ]
            with patch.object(sys, "argv", ["portainer-import.py","--directory",str(root),"--url","https://portainer.invalid"]), \
                 patch.object(portainer_import, "request", side_effect=responses), \
                 patch.object(portainer_import.getpass, "getpass", return_value="api-token"), \
                 patch("builtins.input", return_value="7"):
                with self.assertRaises(SystemExit):
                    portainer_import.main()
        finally:
            temp.cleanup()

    def test_refuses_modified_storage_variable(self):
        temp, root = self.make_bundle()
        try:
            env_file = root / "app/stack.env"
            env_file.write_text(env_file.read_text().replace("/srv/appdata", "/other/path"))
            responses = [
                [{"Id":7,"Name":"target-vm","Status":1,"Type":2}],
                {"ID":"engine-123","Name":"target-vm","Swarm":{"LocalNodeState":"inactive"}},
                []
            ]
            with patch.object(sys, "argv", ["portainer-import.py","--directory",str(root),"--url","https://portainer.invalid"]), \\
                 patch.object(portainer_import, "request", side_effect=responses), \\
                 patch.object(portainer_import.getpass, "getpass", return_value="api-token"), \\
                 patch("builtins.input", return_value="7"):
                with self.assertRaises(SystemExit):
                    portainer_import.main()
        finally:
            temp.cleanup()

    def test_resume_skips_stack_created_by_same_import(self):
        temp, root = self.make_bundle()
        try:
            manifest_hash = hashlib.sha256((root / "manifest.json").read_bytes()).hexdigest()
            (root / "import-history.json").write_text(json.dumps({
                "manifest_sha256": manifest_hash,
                "portainer_url": "https://portainer.invalid",
                "endpoint_id": 7,
                "results": [{"stack":"test-app","stack_id":42,"created":True,"containers_running":True}]
            }))
            responses = [
                [{"Id":7,"Name":"target-vm","Status":1,"Type":2}],
                {"ID":"engine-123","Name":"target-vm","Swarm":{"LocalNodeState":"inactive"}},
                [{"Id":42,"Name":"test-app","EndpointId":7}],
                [{"Names":["/app-container"],"State":"running"}]
            ]
            with patch.object(sys, "argv", ["portainer-import.py","--directory",str(root),"--url","https://portainer.invalid"]), \\
                 patch.object(portainer_import, "request", side_effect=responses), \\
                 patch.object(portainer_import.getpass, "getpass", return_value="api-token"), \\
                 patch("builtins.input", return_value="7"):
                portainer_import.main()
            self.assertEqual(len(responses), 4)
            self.assertIn("test-app", [item["stack"] for item in json.loads((root / "import-history.json").read_text())["results"]])
        finally:
            temp.cleanup()

    def test_import_sends_secret_and_checks_running_container(self):
        temp, root = self.make_bundle(secret=True)
        try:
            calls = []
            def fake_request(base, token, method, path, payload=None, context=None):
                calls.append((method, path, payload))
                if path == "/endpoints":
                    return [{"Id":7,"Name":"target-vm","Status":1,"Type":2}]
                if path == "/endpoints/7/docker/info":
                    return {"ID":"engine-123","Name":"target-vm","Swarm":{"LocalNodeState":"inactive"}}
                if path == "/stacks":
                    return []
                if method == "POST":
                    return {"Id":42}
                if path.endswith("/docker/containers/json?all=1"):
                    return [{"Names":["/app-container"],"State":"running"}]
                raise AssertionError(path)
            with patch.object(sys, "argv", ["portainer-import.py","--directory",str(root),"--url","https://portainer.invalid"]), \
                 patch.object(portainer_import, "request", side_effect=fake_request), \
                 patch.object(portainer_import.getpass, "getpass", side_effect=["api-token","secret-value"]), \
                 patch("builtins.input", side_effect=["7","oui"]):
                portainer_import.main()
            post = next(call for call in calls if call[0] == "POST")
            self.assertEqual(post[2]["Env"], [{"name":"DB_PASSWORD","value":"secret-value"},{"name":"DATA_DIR","value":"/srv/appdata"}])
            history = json.loads((root / "import-history.json").read_text())
            self.assertTrue(history["results"][0]["containers_running"])
            self.assertNotIn("secret-value", (root / "import-history.json").read_text())
        finally:
            temp.cleanup()

if __name__ == "__main__":
    unittest.main()
