#!/usr/bin/env python3
"""Discover and register already-running Portainer Agents in Portainer Server."""
from __future__ import annotations

import argparse
import concurrent.futures
import getpass
import hashlib
import ipaddress
import json
import re
import socket
import ssl
import sys
import time
from pathlib import Path
from urllib.parse import urlsplit

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "common"))
from portainer_api import PortainerAPIError, PortainerClient  # noqa: E402

DEFAULT_PORT = 9001
DEFAULT_TIMEOUT = 1.5
MAX_SCAN_ADDRESSES = 4096


class AgentError(RuntimeError):
    """Expected discovery or registration error."""


def validate_host(value: str) -> str:
    host = value.strip()
    if not host or any(char in host for char in "/\\\\@?#[]"):
        raise AgentError("Adresse d'agent invalide : fournir uniquement une IP ou un nom DNS, sans URL ni port.")
    try:
        address = ipaddress.ip_address(host)
        if address.is_unspecified or address.is_multicast:
            raise AgentError("Adresse IP non exploitable.")
        return str(address)
    except ValueError:
        pass
    if len(host) > 253 or not re.fullmatch(r"(?=.{1,253}$)[A-Za-z0-9](?:[A-Za-z0-9.-]*[A-Za-z0-9])?", host):
        raise AgentError("Nom DNS invalide.")
    if any(not label or len(label) > 63 or label.startswith("-") or label.endswith("-")
           for label in host.rstrip(".").split(".")):
        raise AgentError("Nom DNS invalide.")
    return host.rstrip(".").lower()


def validate_port(port: int) -> int:
    if not 1 <= port <= 65535:
        raise AgentError("Le port doit être compris entre 1 et 65535.")
    return port


def probe_agent(host: str, port: int = DEFAULT_PORT, timeout: float = DEFAULT_TIMEOUT) -> dict:
    """Check the Agent's TLS listener and its public HTTPS /ping endpoint."""
    host = validate_host(host)
    validate_port(port)
    if not 0.1 <= timeout <= 10:
        raise AgentError("Le délai de contrôle doit être compris entre 0,1 et 10 secondes.")
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
    context.check_hostname = False
    context.verify_mode = ssl.CERT_NONE  # Agent certificates are commonly self-signed; no credentials are sent.
    try:
        with socket.create_connection((host, port), timeout=timeout) as raw:
            with context.wrap_socket(raw, server_hostname=host if not _is_ip(host) else None) as connection:
                certificate = connection.getpeercert(binary_form=True)
                if not certificate:
                    raise AgentError("Le service TLS n'a présenté aucun certificat.")
                fingerprint = hashlib.sha256(certificate).hexdigest()
                request_host = f"[{host}]" if ":" in host else host
                request = (
                    f"GET /ping HTTP/1.1\r\nHost: {request_host}:{port}\r\n"
                    "Connection: close\r\nUser-Agent: VM-preparation-agent-discovery\r\n\r\n"
                )
                connection.sendall(request.encode("ascii"))
                response = connection.recv(4096)
        first_line = response.split(b"\r\n", 1)[0].decode("ascii", "replace")
        match = re.match(r"^HTTP/1\.[01] ([0-9]{3})(?:\s|$)", first_line)
        if not match or int(match.group(1)) != 204:
            raise AgentError(f"Le port répond, mais /ping n'a pas retourné HTTP 204 ({first_line[:100]}).")
        return {
            "address": host,
            "port": port,
            "status": "portainer-agent",
            "http_status": 204,
            "certificate_sha256": fingerprint,
        }
    except AgentError:
        raise
    except (OSError, ssl.SSLError, TimeoutError) as exc:
        raise AgentError(f"Agent inaccessible ou TLS invalide : {exc.__class__.__name__}.") from None


def _is_ip(host: str) -> bool:
    try:
        ipaddress.ip_address(host)
        return True
    except ValueError:
        return False


def discover(networks: list[str], targets: list[str], port: int, timeout: float,
             max_addresses: int = MAX_SCAN_ADDRESSES, workers: int = 32) -> tuple[list[dict], list[dict]]:
    """Probe only explicitly supplied hosts and IPv4 CIDRs; never infer or scan a LAN."""
    validate_port(port)
    if not 0.1 <= timeout <= 10:
        raise AgentError("Le délai de contrôle doit être compris entre 0,1 et 10 secondes.")
    if not 1 <= workers <= 128:
        raise AgentError("Le nombre de sondes simultanées doit être compris entre 1 et 128.")
    candidates: set[str] = set()
    for target in targets:
        candidates.add(validate_host(target))
    total = 0
    for value in networks:
        try:
            network = ipaddress.ip_network(value, strict=False)
        except ValueError as exc:
            raise AgentError(f"Réseau invalide {value!r} : {exc}") from None
        if network.version != 4:
            raise AgentError("La découverte CIDR prend en charge IPv4 ; les hôtes IPv6/DNS peuvent être ajoutés explicitement avec --target.")
        count = network.num_addresses
        total += count
        if total > max_addresses:
            raise AgentError(
                f"Découverte limitée à {max_addresses} adresses par exécution (réseaux fournis : {total}). "
                "Découper le réseau en plages plus petites et relancer."
            )
        candidates.update(str(address) for address in network.hosts())
    if not candidates:
        raise AgentError("Fournir au moins un --network CIDR ou un --target explicite.")
    found, failed = [], []
    with concurrent.futures.ThreadPoolExecutor(max_workers=workers) as pool:
        futures = {pool.submit(probe_agent, host, port, timeout): host for host in sorted(candidates)}
        for future in concurrent.futures.as_completed(futures):
            host = futures[future]
            try:
                found.append(future.result())
            except AgentError as exc:
                failed.append({"address": host, "reason": str(exc)})
    found.sort(key=lambda item: item["address"])
    failed.sort(key=lambda item: item["address"])
    return found, failed


def load_api_key(path: str | None) -> str:
    if not path:
        token = getpass.getpass("Jeton API Portainer (saisie masquée) : ").strip()
    else:
        key_path = Path(path)
        if not key_path.is_file() or key_path.is_symlink():
            raise AgentError("Fichier de jeton API absent ou lien symbolique refusé.")
        if key_path.stat().st_mode & 0o077:
            raise AgentError("Le fichier de jeton API doit être protégé en 0600.")
        token = key_path.read_text(encoding="utf-8").strip()
    if not token:
        raise AgentError("Jeton API vide.")
    return token


def connect_portainer(url: str | None, key_file: str | None, ca_cert: str | None):
    base = (url or input("URL HTTPS de Portainer Server : ").strip()).rstrip("/")
    parsed = urlsplit(base)
    if parsed.scheme != "https" or not parsed.netloc or parsed.username or parsed.password or parsed.query or parsed.fragment:
        raise AgentError("Fournir une URL HTTPS Portainer valide, sans identifiants ni paramètres.")
    context = ssl.create_default_context(cafile=ca_cert) if ca_cert else ssl.create_default_context()
    return base, PortainerClient(base, load_api_key(key_file), context=context)


def normalize_fingerprint(value: str) -> str:
    normalized = value.replace(":", "").replace(" ", "").lower()
    if not re.fullmatch(r"[a-f0-9]{64}", normalized):
        raise AgentError("Empreinte SHA-256 invalide ; fournir 64 caractères hexadécimaux.")
    return normalized


def add_agent(client: PortainerClient, address: str, name: str, expected_docker_name: str,
              port: int = DEFAULT_PORT, timeout: float = DEFAULT_TIMEOUT,
              probe_result: dict | None = None) -> dict:
    """Create one Agent endpoint, then verify its Docker identity without deleting on mismatch."""
    host = validate_host(address)
    validate_port(port)
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._ -]{0,63}", name.strip()):
        raise AgentError("Nom Portainer invalide (64 caractères maximum, sans caractères de contrôle).")
    expected = expected_docker_name.strip()
    if not expected or len(expected) > 255 or any(ord(char) < 32 for char in expected):
        raise AgentError("Le nom d'hôte Docker attendu est obligatoire.")
    probe = probe_result or probe_agent(host, port, timeout)
    endpoint_host = f"[{host}]" if ":" in host else host
    url = f"tcp://{endpoint_host}:{port}"
    endpoints = client.request("GET", "/endpoints")
    if not isinstance(endpoints, list):
        raise AgentError("Réponse Portainer invalide lors de la lecture des environnements.")
    existing_url = next((item for item in endpoints if str(item.get("URL", "")).rstrip("/") == url), None)
    if existing_url:
        if existing_url.get("Type") != 2:
            raise AgentError("Cette URL est déjà enregistrée dans Portainer, mais pas comme Agent classique. Aucun changement effectué.")
        endpoint_id = existing_url.get("Id")
        if not isinstance(endpoint_id, int):
            raise AgentError("Un environnement utilise déjà cette URL, mais son identifiant Portainer est invalide.")
        info = client.request("GET", f"/endpoints/{endpoint_id}/docker/info")
        actual = str(info.get("Name", "")).strip()
        if actual.casefold() != expected.casefold():
            raise AgentError(f"Cet Agent est déjà enregistré (ID {endpoint_id}), mais son identité Docker est {actual!r}, attendue {expected!r}.")
        return {"created": False, "endpoint": existing_url, "probe": probe, "identity_verified": True}
    if any(item.get("Name", "").casefold() == name.casefold() for item in endpoints):
        raise AgentError(f"Un environnement Portainer porte déjà le nom {name!r}. Aucun changement effectué.")
    created = client.request_multipart("POST", "/endpoints", {
        "Name": name.strip(),
        "URL": url,
        "EndpointCreationType": "2",
        "TLS": "true",
        "TLSSkipVerify": "true",
        "TLSSkipClientVerify": "true",
    })
    endpoint_id = created.get("Id")
    if not isinstance(endpoint_id, int):
        raise AgentError("Portainer n'a pas retourné d'identifiant d'environnement après la création.")
    deadline = time.monotonic() + 30
    last_error = None
    while time.monotonic() < deadline:
        try:
            info = client.request("GET", f"/endpoints/{endpoint_id}/docker/info")
            break
        except PortainerAPIError as exc:
            last_error = exc
            time.sleep(2)
    else:
        raise AgentError(
            f"Environnement créé (ID {endpoint_id}), mais l'API Docker de l'Agent reste inaccessible après 30 s : "
            f"{last_error}. Ne pas recréer l'environnement ; vérifier le réseau et les paramètres TLS dans Portainer."
        ) from None
    actual = str(info.get("Name", "")).strip()
    if actual.casefold() != expected.casefold():
        raise AgentError(
            f"Environnement créé (ID {endpoint_id}), mais identité inattendue : Docker annonce {actual!r}, "
            f"attendu {expected!r}. L'environnement est conservé pour inspection ; ne pas déployer dessus."
        )
    return {"created": True, "endpoint": created, "probe": probe, "identity_verified": True}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    scan = sub.add_parser("discover", help="Découvrir les Agents sur des cibles/réseaux explicitement fournis")
    scan.add_argument("--network", action="append", default=[], help="CIDR IPv4 à sonder (max. 4096 adresses au total)")
    scan.add_argument("--target", action="append", default=[], help="IP ou nom DNS précis à sonder (répétable)")
    scan.add_argument("--port", type=int, default=DEFAULT_PORT)
    scan.add_argument("--timeout", type=float, default=DEFAULT_TIMEOUT)
    scan.add_argument("--workers", type=int, default=32)
    scan.add_argument("--json", action="store_true", help="Afficher les résultats en JSON")

    add = sub.add_parser("add", help="Ajouter un Agent déjà déployé comme environnement Portainer")
    add.add_argument("--address", required=True, help="IP ou nom DNS de l'Agent")
    add.add_argument("--port", type=int, default=DEFAULT_PORT)
    add.add_argument("--name", required=True, help="Nom de l'environnement dans Portainer")
    add.add_argument("--expected-docker-name", required=True, help="Nom d'hôte attendu, lu dans Docker Engine")
    add.add_argument("--portainer-url", help="URL HTTPS de Portainer Server")
    add.add_argument("--api-key-file", help="Fichier local contenant le jeton API (permissions 0600)")
    add.add_argument("--ca-cert", help="CA privée de Portainer Server ; TLS reste vérifié")
    add.add_argument("--timeout", type=float, default=DEFAULT_TIMEOUT)
    add.add_argument("--expected-fingerprint", help="Empreinte SHA-256 vérifiée indépendamment (obligatoire avec --yes)")
    add.add_argument("--yes", action="store_true", help="Confirmer l'ajout après affichage de l'empreinte TLS")

    args = parser.parse_args()
    try:
        if args.command == "discover":
            found, failed = discover(args.network, args.target, args.port, args.timeout, workers=args.workers)
            if args.json:
                print(json.dumps({"agents": found, "other_hosts": failed}, ensure_ascii=False, indent=2))
            else:
                print(f"Agents Portainer détectés : {len(found)}")
                for agent in found:
                    print(f"  {agent['address']}:{agent['port']}  TLS SHA256 {agent['certificate_sha256']}")
                print(f"Hôtes sans Agent confirmé : {len(failed)}")
            return 0
        base, client = connect_portainer(args.portainer_url, args.api_key_file, args.ca_cert)
        candidate = probe_agent(args.address, args.port, args.timeout)
        print(f"Agent confirmé par HTTPS /ping : {args.address}:{args.port}")
        print(f"Empreinte du certificat TLS (SHA-256) : {candidate['certificate_sha256']}")
        print(f"Nom Portainer : {args.name}")
        print(f"Nom Docker attendu : {args.expected_docker_name}")
        print("Attention : le certificat Agent est auto-signé et Portainer utilise le mode TLS skip-verify.")
        print("Vérifier l'empreinte via un canal de confiance avant de confirmer (protection TOFU).")
        expected_fingerprint = args.expected_fingerprint
        if not expected_fingerprint and args.yes:
            raise AgentError("--yes exige --expected-fingerprint vérifiée indépendamment.")
        if not expected_fingerprint:
            expected_fingerprint = input("Empreinte SHA-256 obtenue par un canal indépendant : ").strip()
        if normalize_fingerprint(expected_fingerprint) != candidate["certificate_sha256"]:
            raise AgentError("L'empreinte TLS ne correspond pas à celle vérifiée indépendamment ; ajout annulé.")
        if not args.yes:
            confirmation = input("Saisir AJOUTER pour créer cet environnement Portainer : ").strip()
            if confirmation != "AJOUTER":
                raise AgentError("Ajout annulé.")
        result = add_agent(client, args.address, args.name, args.expected_docker_name, args.port, args.timeout, probe_result=candidate)
        endpoint = result["endpoint"]
        if result["created"]:
            print(f"[OK] Environnement ajouté : ID {endpoint['Id']} — {endpoint.get('Name')}")
            print(f"[OK] Identité Docker confirmée : {args.expected_docker_name}")
        else:
            print(f"[INFO] Cet Agent est déjà enregistré (ID {endpoint.get('Id')}, nom {endpoint.get('Name')}).")
        print(f"[INFO] Portainer Server utilisé : {base}")
        return 0
    except (AgentError, PortainerAPIError, OSError, ValueError) as exc:
        print(f"[ERREUR] {exc}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
