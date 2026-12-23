import importlib.util
import io
import json
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[3]
SCRIPT = ROOT / "profiles/administration/portainer-agents.py"
SPEC = importlib.util.spec_from_file_location("portainer_agents", SCRIPT)
agents = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = agents
SPEC.loader.exec_module(agents)


class FakePortainer:
    def __init__(self, endpoints=None, docker_info=None):
        self.endpoints = endpoints or []
        self.docker_info = docker_info or {"Name": "vm-media"}
        self.created_fields = None
        self.calls = []

    def request(self, method, path, payload=None):
        self.calls.append((method, path))
        if path == "/endpoints":
            return self.endpoints
        if path.endswith("/docker/info"):
            return self.docker_info
        raise AssertionError(path)

    def request_multipart(self, method, path, fields):
        self.created_fields = fields
        result = {"Id": 42, "Name": fields["Name"], "URL": fields["URL"], "Type": 2}
        self.endpoints.append(result)
        return result


class AgentDiscoveryTests(unittest.TestCase):
    def test_fingerprint_must_be_sha256_and_normalizes_colons(self):
        value = "ab" * 32
        self.assertEqual(agents.normalize_fingerprint(":".join(value[i:i+2] for i in range(0, 64, 2))), value)
        with self.assertRaises(agents.AgentError):
            agents.normalize_fingerprint("not-a-fingerprint")

    def test_validate_host_rejects_urls_and_invalid_hosts(self):
        for value in ("https://host:9001", "host/path", "bad host", ""):
            with self.subTest(value=value), self.assertRaises(agents.AgentError):
                agents.validate_host(value)
        self.assertEqual(agents.validate_host("VM-MEDIA.local"), "vm-media.local")

    def test_discovery_requires_explicit_targets_and_limits_cidr_size(self):
        with self.assertRaises(agents.AgentError):
            agents.discover([], [], 9001, 0.2)
        with self.assertRaises(agents.AgentError):
            agents.discover(["10.0.0.0/16"], [], 9001, 0.2)
        with patch.object(agents, "probe_agent", side_effect=lambda host, port, timeout: {
            "address": host, "port": port, "status": "portainer-agent",
            "certificate_sha256": "a" * 64,
        }) as probe:
            found, failed = agents.discover(["192.0.2.0/30"], [], 9001, 0.2, workers=2)
        self.assertEqual([item["address"] for item in found], ["192.0.2.1", "192.0.2.2"])
        self.assertEqual(failed, [])
        self.assertEqual(probe.call_count, 2)

    @patch.object(agents, "probe_agent", return_value={"certificate_sha256": "b" * 64})
    def test_add_creates_tls_agent_and_checks_docker_identity(self, _probe):
        client = FakePortainer(docker_info={"Name": "vm-media"})
        result = agents.add_agent(client, "192.0.2.10", "VM Media", "vm-media",
                                  probe_result={"certificate_sha256": "b" * 64})
        self.assertTrue(result["created"])
        self.assertTrue(result["identity_verified"])
        self.assertEqual(client.created_fields["EndpointCreationType"], "2")
        self.assertEqual(client.created_fields["URL"], "tcp://192.0.2.10:9001")
        self.assertEqual(client.created_fields["TLS"], "true")
        self.assertEqual(client.created_fields["TLSSkipVerify"], "true")

    @patch.object(agents, "probe_agent", return_value={"certificate_sha256": "c" * 64})
    def test_existing_endpoint_is_not_duplicated_and_identity_is_checked(self, _probe):
        existing = {"Id": 7, "Name": "VM Media", "URL": "tcp://192.0.2.10:9001", "Type": 2}
        client = FakePortainer(endpoints=[existing], docker_info={"Name": "vm-media"})
        result = agents.add_agent(client, "192.0.2.10", "VM Media", "vm-media",
                                  probe_result={"certificate_sha256": "c" * 64})
        self.assertFalse(result["created"])
        self.assertTrue(result["identity_verified"])
        self.assertIsNone(client.created_fields)

    @patch.object(agents, "probe_agent", return_value={"certificate_sha256": "d" * 64})
    def test_wrong_docker_identity_is_never_reported_as_success(self, _probe):
        client = FakePortainer(docker_info={"Name": "unexpected-host"})
        with self.assertRaisesRegex(agents.AgentError, "identité inattendue"):
            agents.add_agent(client, "192.0.2.11", "VM Media", "vm-media",
                             probe_result={"certificate_sha256": "d" * 64})
        self.assertEqual(len(client.endpoints), 1)
        self.assertEqual(client.endpoints[0]["Id"], 42)

    def test_multipart_request_uses_valid_crlf_framing(self):
        from portainer_api import PortainerClient
        class Response:
            def __enter__(self): return self
            def __exit__(self, *_): return False
            def read(self): return b'{"Id": 3}'
        client = PortainerClient("https://portainer.example", "pt_test-token")
        with patch("portainer_api.urllib.request.urlopen", return_value=Response()) as urlopen:
            result = client.request_multipart("POST", "/endpoints", {"Name": "VM test", "TLS": "true"})
        request = urlopen.call_args.args[0]
        body = request.data
        self.assertEqual(result, {"Id": 3})
        self.assertIn(b"Content-Disposition: form-data; name=\"Name\"\r\n\r\n", body)
        self.assertIn(b"VM test\r\n", body)
        self.assertIn("multipart/form-data; boundary=", request.headers["Content-type"])

if __name__ == "__main__":
    unittest.main()
