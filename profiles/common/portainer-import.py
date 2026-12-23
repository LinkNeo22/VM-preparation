#!/usr/bin/env python3
"""Importation différée de stacks Compose dans Portainer Server (API officielle)."""
from __future__ import annotations
import argparse, getpass, hashlib, json, os, re, ssl, sys, time
from pathlib import Path
from portainer_api import PortainerClient

def fail(message: str) -> None:
    raise SystemExit(f"[ERREUR] {message}")

def read_json(path: Path):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except Exception as exc:
        fail(f"JSON invalide ({path}): {exc}")

def safe_child(directory: Path, relative: str) -> Path:
    rel = Path(relative)
    if rel.is_absolute() or ".." in rel.parts:
        fail(f"Chemin de fichier interdit dans le manifeste : {relative}")
    target = (directory / rel).resolve()
    if directory.resolve() not in target.parents:
        fail(f"Chemin hors du dossier de déploiement : {relative}")
    return target

def request(base: str, token: str, method: str, path: str, payload=None, context=None):
    try:
        return PortainerClient(base, token, context=context).request(method, path, payload)
    except Exception as exc:
        fail(str(exc))

def parse_env(path: Path) -> dict[str, str]:
    values = {}
    if not path.exists():
        return values
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        value = value.strip()
        if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
            value = value[1:-1]
        values[key.strip()] = value
    return values

def verify_proof(directory: Path, manifest: dict):
    proof_path = directory / "target-verification.json"
    if not proof_path.is_file():
        fail("Preuve absente. Exécuter verify-target.py sur la VM cible et placer target-verification.json dans le dossier importé.")
    proof = read_json(proof_path)
    target = manifest["target"]
    for key in ("vm_name", "docker_engine_id", "machine_id_sha256"):
        if proof.get(key) != target.get(key):
            fail(f"Identité de VM incohérente dans la preuve ({key}).")
    if proof.get("checks_passed") is not True:
        fail("La vérification locale de la VM cible n'a pas réussi.")
    if proof.get("manifest_sha256") != hashlib.sha256((directory / "manifest.json").read_bytes()).hexdigest():
        fail("La preuve a été produite pour un autre manifeste.")

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--directory", required=True, help="Dossier de déploiement décompressé")
    parser.add_argument("--url", help="URL HTTPS de Portainer Server")
    parser.add_argument("--ca-cert", help="CA privée facultative (TLS reste vérifié)")
    parser.add_argument("--endpoint-id", type=int, help="Endpoint Docker à utiliser sans sélection interactive")
    parser.add_argument("--api-key-file", help="Fichier local protégé contenant le jeton API")
    parser.add_argument("--yes", action="store_true", help="Confirmer explicitement l’import sans question interactive")
    parser.add_argument("--confirm-dhcp-authority", action="store_true", help="Confirmer qu’aucun autre serveur DHCPv4 n’est actif sur le segment Kea")
    args = parser.parse_args()
    directory = Path(args.directory).resolve()
    manifest_path = directory / "manifest.json"
    if not manifest_path.is_file():
        fail("manifest.json absent.")
    manifest = read_json(manifest_path)
    if manifest.get("manifest_version") != 1 or not isinstance(manifest.get("applications"), list):
        fail("Version ou structure de manifeste non prise en charge.")
    verify_proof(directory, manifest)
    apps = manifest["applications"]
    if not apps:
        fail("Aucune application dans le manifeste.")
    if any(app.get("service") == "kea" for app in apps):
        print("\\n[AVERTISSEMENT DHCP] Kea peut distribuer des adresses IP sur le réseau local.")
        print("Vérifier immédiatement que le DHCP de la box/routeur et tout autre DHCP concurrent sont désactivés.")
        if args.confirm_dhcp_authority:
            print("[OK] Autorité DHCP confirmée par --confirm-dhcp-authority.")
        else:
            if not sys.stdin.isatty():
                fail("Import Kea non interactif : ajouter --confirm-dhcp-authority après vérification du réseau.")
            confirmation = input("Saisir OUI pour confirmer qu'aucun autre serveur DHCP n'est actif : ").strip()
            if confirmation != "OUI":
                fail("Import Kea annulé : autorité DHCP non confirmée.")
    print("Stacks à importer :")
    for app in apps:
        print(f" - {app['stack_name']} ({app['service']})")
    base = args.url or input("URL HTTPS de Portainer Server : ").strip()
    if not re.fullmatch(r"https://[^/\s]+(?::[0-9]+)?(?:/[^ \s]*)?", base):
        fail("Portainer doit être fourni en HTTPS.")
    if args.api_key_file:
        key_path = Path(args.api_key_file)
        if not key_path.is_file() or key_path.is_symlink():
            fail("Fichier de jeton API absent ou lien symbolique refusé.")
        if key_path.stat().st_mode & 0o077:
            fail("Le fichier de jeton API doit être protégé en 0600 (aucun droit pour groupe/autres).")
        token = key_path.read_text(encoding="utf-8").strip()
    else:
        token = getpass.getpass("Jeton API Portainer (saisie masquée) : ").strip()
    if not token:
        fail("Jeton API vide.")
    context = ssl.create_default_context(cafile=args.ca_cert) if args.ca_cert else ssl.create_default_context()
    endpoints = request(base, token, "GET", "/endpoints", context=context)
    if not isinstance(endpoints, list) or not endpoints:
        fail("Aucun endpoint Docker disponible.")
    print("\nEnvironnements disponibles :")
    for ep in endpoints:
        print(f" {ep.get('Id')}: {ep.get('Name')} (status={ep.get('Status')}, type={ep.get('Type')})")
    selected = str(args.endpoint_id) if args.endpoint_id is not None else input("ID de l'endpoint correspondant à la VM préparée : ").strip()
    if not selected.isdigit():
        fail("ID d'endpoint invalide.")
    endpoint_id = int(selected)
    endpoint = next((e for e in endpoints if e.get("Id") == endpoint_id), None)
    if endpoint is None or endpoint.get("Status") != 1:
        fail("Endpoint absent ou hors ligne.")
    if endpoint.get("Type") not in (1, 2, 4):
        fail("Endpoint sélectionné non Docker ou non pris en charge.")
    info = request(base, token, "GET", f"/endpoints/{endpoint_id}/docker/info", context=context)
    expected = manifest["target"]
    if info.get("ID") != expected.get("docker_engine_id"):
        fail("Identifiant Docker Engine différent : déploiement bloqué (mauvaise VM probable).")
    if str(info.get("Name", "")).lower() != str(expected.get("vm_name", "")).lower():
        fail("Nom de l'hôte Docker différent : déploiement bloqué.")
    if info.get("Swarm", {}).get("LocalNodeState") == "active":
        fail("L'endpoint est Swarm ; seules les stacks Docker Standalone sont prises en charge.")
    existing = request(base, token, "GET", "/stacks", context=context)
    manifest_sha = hashlib.sha256(manifest_path.read_bytes()).hexdigest()
    history_path = directory / "import-history.json"
    history = {"manifest_sha256": manifest_sha, "portainer_url": base, "endpoint_id": endpoint_id, "results": []}
    if history_path.is_file():
        previous = read_json(history_path)
        if (previous.get("manifest_sha256") == manifest_sha
                and previous.get("portainer_url") == base
                and previous.get("endpoint_id") == endpoint_id
                and isinstance(previous.get("results"), list)):
            history = previous
    previous_results = {item.get("stack"): item for item in history["results"] if isinstance(item, dict)}
    conflicts = []
    resumed = []
    prepared = []
    for app in apps:
        name = app["stack_name"]
        compose_path = safe_child(directory, app["compose"])
        if not compose_path.is_file():
            fail(f"Compose absent : {app['compose']}")
        compose = compose_path.read_text(encoding="utf-8")
        if hashlib.sha256(compose.encode()).hexdigest() != app["compose_sha256"]:
            fail(f"Compose modifié depuis la préparation : {app['compose']}")
        env_path = safe_child(directory, app.get("stack_env", ""))
        env = parse_env(env_path)
        required = app.get("environment_variables", [])
        for key in required:
            if key.endswith("_DIR") and key in app.get("storage_paths", {}):
                if env.get(key) != app["storage_paths"][key]:
                    fail(f"Chemin de stockage {key} modifié après vérification de la VM cible pour {name}. Refaire la préparation.")
        found = next((s for s in existing if s.get("Name") == name and s.get("EndpointId") == endpoint_id), None)
        if found is not None:
            prior = previous_results.get(name, {})
            if prior.get("created") is True and str(prior.get("stack_id")) == str(found.get("Id")):
                resumed.append((app, found.get("Id")))
            else:
                conflicts.append(name)
            continue
        for key in required:
            if key not in env or (key in app.get("secret_variables", []) and env.get(key) in ("", "<SECRET_REQUIRED>")):
                value = getpass.getpass(f"Secret/variable {key} pour {name} : ") if key in app.get("secret_variables", []) else input(f"Valeur {key} pour {name} : ")
                if not value and key in app.get("secret_variables", []):
                    fail(f"Secret obligatoire absent : {key}")
                env[key] = value
        prepared.append((app, compose, [{"name": k, "value": v} for k, v in env.items() if k in required]))
    if conflicts:
        fail("Stacks déjà existantes sans correspondance avec cet historique d'import : " + ", ".join(conflicts) + ". Aucun écrasement n'est autorisé.")
    for app, stack_id in resumed:
        compose = safe_child(directory, app["compose"]).read_text(encoding="utf-8")
        names = re.findall(r"^\s*container_name:\s*([^\s#]+)", compose, re.MULTILINE)
        if not names:
            names = [f"divertissement-{app['service']}"]
        containers = request(base, token, "GET", f"/endpoints/{endpoint_id}/docker/containers/json?all=1", context=context)
        states = {name.lstrip("/"): item.get("State") for item in containers for name in item.get("Names", [])}
        if not all(states.get(name) == "running" for name in names):
            fail(f"Stack {app['stack_name']} déjà créée par cet import mais conteneurs non opérationnels ; corriger dans Portainer avant reprise.")
        print(f"[OK] Stack {app['stack_name']} déjà importée (ID {stack_id}), reprise sans doublon.")
    print(f"\nCible confirmée : {expected['vm_name']} / Docker Engine {expected['docker_engine_id']}")
    print(f"Endpoint Portainer : {endpoint_id} ({endpoint.get('Name')})")
    if prepared and not args.yes:
        confirmation = input(f"Créer {len(prepared)} nouvelle(s) stack(s) sans remplacer aucune stack existante ? [oui/N] ").strip().lower()
        if confirmation not in ("oui", "o", "yes", "y"):
            fail("Importation annulée.")
    if not prepared:
        print("[OK] Aucune nouvelle stack à importer ; la reprise est déjà complète.")
    history["manifest_sha256"] = manifest_sha
    history["portainer_url"] = base
    history["endpoint_id"] = endpoint_id
    def save_history():
        history_path.write_text(json.dumps(history, indent=2) + "\n", encoding="utf-8")
        os.chmod(history_path, 0o600)
    save_history()
    for app, compose, env in prepared:
        payload = {"Name": app["stack_name"], "StackFileContent": compose,
                   "Env": env, "FromAppTemplate": False}
        result = request(base, token, "POST",
                         f"/stacks/create/standalone/string?endpointId={endpoint_id}",
                         payload, context=context)
        stack_id = result.get("Id")
        history["results"].append({"stack": app["stack_name"], "stack_id": stack_id, "created": bool(stack_id)})
        save_history()
        if not stack_id:
            fail(f"Portainer n'a pas retourné d'identifiant pour {app['stack_name']}. Consulter l'historique partiel.")
        print(f"[OK] Stack {app['stack_name']} créée (ID {stack_id}).")
        names = re.findall(r"^\s*container_name:\s*([^\s#]+)", compose, re.MULTILINE)
        if not names:
            names = [f"divertissement-{app['service']}"]
        deadline = time.monotonic() + 180
        running = False
        while time.monotonic() < deadline:
            containers = request(base, token, "GET", f"/endpoints/{endpoint_id}/docker/containers/json?all=1", context=context)
            states = {}
            for container in containers:
                for container_name in container.get("Names", []):
                    states[container_name.lstrip("/")] = container.get("State")
            if all(states.get(container_name) == "running" for container_name in names):
                running = True
                break
            time.sleep(5)
        history["results"][-1]["containers_running"] = running
        save_history()
        if not running:
            fail(f"Stack {app['stack_name']} créée, mais les conteneurs ne sont pas tous running après 180 secondes. Consulter Portainer.")
    history_path = directory / "import-history.json"
    history_path.write_text(json.dumps(history, indent=2) + "\n", encoding="utf-8")
    os.chmod(history_path, 0o600)
    print(f"[OK] Historique : {history_path}")

if __name__ == "__main__":
    main()
