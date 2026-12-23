#!/usr/bin/env python3
"""Préparation et export sans dépendance à Portainer Server."""
from __future__ import annotations
import argparse, datetime as dt, hashlib, json, os, re, shutil, socket, subprocess, sys, zipfile
from pathlib import Path

FORMAT_VERSION = 1
SECRET_NAMES = {"DB_PASSWORD", "POSTGRES_PASSWORD", "IMMICH_API_KEY", "ROMM_DB_PASSWORD", "ROMM_DB_ROOT_PASSWORD", "ROMM_AUTH_SECRET_KEY", "API_KEY", "TOKEN", "PASSWORD", "SECRET"}
PROFILE_SERVICES = {
    "divertissement": {"jellyfin", "navidrome", "audiobookshelf", "kavita", "immich", "romm"},
    "reseau": {"adguardhome", "pihole", "technitium", "unbound", "nginx-proxy-manager", "traefik", "kea"},
    "administration": {"uptime-kuma", "beszel-hub", "dozzle", "netbox"},
}

def fail(message: str) -> None:
    raise SystemExit(f"[ERREUR] {message}")

def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()

def parse_env(path: Path) -> dict[str, str]:
    values: dict[str, str] = {}
    for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        if "=" not in line:
            fail(f"Ligne .env invalide ({path}:{number}).")
        key, value = line.split("=", 1)
        key = key.strip()
        value = value.strip()
        if not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", key):
            fail(f"Nom de variable invalide dans {path}:{number}.")
        if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
            value = value[1:-1]
        values[key] = value
    return values

def engine_identity() -> dict:
    try:
        info = subprocess.run(["docker", "info", "--format", "{{json .}}"], check=True,
                              capture_output=True, text=True, timeout=15)
        docker_info = json.loads(info.stdout)
        engine_id = str(docker_info.get("ID", "")).strip()
    except Exception as exc:
        fail(f"Impossible de lire l'identité Docker locale : {exc}")
    if not engine_id:
        fail("Docker n'a pas fourni d'identifiant Engine stable.")
    machine_id_path = Path("/etc/machine-id")
    if not machine_id_path.is_file():
        fail("/etc/machine-id absent : identité de VM non vérifiable.")
    machine_hash = sha256(machine_id_path.read_bytes().strip())
    return {"vm_name": socket.gethostname(), "docker_engine_id": engine_id,
            "machine_id_sha256": machine_hash}

def prepare(args) -> Path:
    os.umask(0o077)
    data_dir = Path(args.data_dir).resolve()
    services = [item.strip() for item in args.services.split(",") if item.strip()]
    allowed_services = PROFILE_SERVICES.get(args.profile)
    if allowed_services is None:
        fail(f"Profil non pris en charge par le moteur commun : {args.profile}")
    if not services or len(set(services)) != len(services) or any(s not in allowed_services for s in services):
        fail("Liste de services invalide ou dupliquée pour ce profil.")
    if not (data_dir / ".env").is_file():
        fail(f"Fichier de variables absent : {data_dir}/.env")
    env_values = parse_env(data_dir / ".env")
    identity = engine_identity()
    stamp = dt.datetime.now(dt.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    bundle = data_dir / "deployments" / f"{args.profile}-{identity['vm_name']}-{stamp}"
    bundle.mkdir(parents=True, mode=0o700, exist_ok=False)
    applications = []
    for service in services:
        source = data_dir / "stacks" / service / "compose.yaml"
        if not source.is_file():
            fail(f"Compose absent pour {service}: {source}")
        compose = source.read_text(encoding="utf-8")
        refs = sorted(set(re.findall(r"(?<!\$)\$\{([A-Za-z_][A-Za-z0-9_]*)", compose)))
        # Les interpolations avec une valeur par défaut (ex. ${TZ:-Etc/UTC})
        # sont facultatives et ne doivent pas exiger une entrée dans .env.
        required_refs = set(re.findall(r'\$\{([A-Za-z_][A-Za-z0-9_]*)\s*:\?', compose))
        missing = sorted(key for key in required_refs if key not in env_values)
        if missing:
            fail(f"Variables obligatoires absentes pour {service}: {', '.join(missing)}")
        refs = sorted(key for key in refs if key in env_values)
        service_dir = bundle / service
        service_dir.mkdir(mode=0o700)
        compose_target = service_dir / "compose.yaml"
        compose_target.write_text(compose, encoding="utf-8")
        os.chmod(compose_target, 0o640)
        secret_keys = sorted(k for k in refs if k.upper() in SECRET_NAMES or any(x in k.upper() for x in ("PASSWORD", "TOKEN", "SECRET", "API_KEY", "PRIVATE_KEY", "CREDENTIAL", "_AUTH")) or k.upper().endswith("_KEY"))
        public_keys = [k for k in refs if k not in secret_keys]
        stack_env = service_dir / "stack.env"
        stack_env.write_text("".join(f"{k}={env_values[k]}\n" for k in refs), encoding="utf-8")
        os.chmod(stack_env, 0o600)
        example = service_dir / "stack.env.example"
        example.write_text("".join(f"{k}={'<SECRET_REQUIRED>' if k in secret_keys else env_values[k]}\n" for k in refs), encoding="utf-8")
        os.chmod(example, 0o640)
        storage = {k: env_values[k] for k in refs if k.endswith("_DIR") and env_values.get(k)}
        storage_files = {}
        bind_sources = []
        bind_sources.extend(
            next((group for group in match if group), "")
            for match in re.findall(r'^\s*source:\s*("([^"]+)"|\'([^\']+)\'|([^\s#]+))', compose, re.MULTILINE)
        )
        bind_sources.extend(re.findall(r'^\s*-\s+(.+):/[^:\s]+', compose, re.MULTILINE))
        for index, raw_source in enumerate(bind_sources, 1):
            source_path = raw_source.strip().strip("\"'")
            def replace_variable(match):
                variable = match.group(1)
                if variable not in env_values:
                    fail(f"Variable de stockage absente pour {service}: {variable}")
                return env_values[variable]
            source_path = re.sub(r'\$\{([A-Za-z_][A-Za-z0-9_]*)(?::[^}]*)?\}', replace_variable, source_path)
            if source_path.startswith("/"):
                if Path(source_path).is_file():
                    storage_files[f"compose_file_bind_{index}"] = source_path
                else:
                    storage[f"compose_bind_{index}"] = source_path
        applications.append({
            "service": service, "stack_name": f"{args.profile}-{service}",
            "compose": f"{service}/compose.yaml", "stack_env": f"{service}/stack.env",
            "stack_env_example": f"{service}/stack.env.example",
            "compose_sha256": sha256(compose.encode()),
            "stack_env_sha256": sha256(stack_env.read_bytes()),
            "environment_variables": refs, "secret_variables": secret_keys,
            "non_secret_variables": public_keys, "storage_paths": storage,
            "storage_files": storage_files
        })
    manifest = {
        "manifest_version": FORMAT_VERSION, "profile": args.profile,
        "created_at": dt.datetime.now(dt.timezone.utc).isoformat(),
        "target": identity, "applications": applications,
        "notes": ["Les chemins Compose sont des chemins de la VM cible, jamais de la machine d'administration.",
                  "Les secrets de stack.env ne doivent pas être partagés en clair."]
    }
    if args.profile == "reseau" and "kea" in services:
        manifest["deployment_warnings"] = [
            "Kea DHCPv4 will answer DHCP requests on the selected LAN interface. Immediately before import/start, confirm that the router DHCP server and every other DHCP server on this broadcast segment are disabled."
        ]
    manifest_path = bundle / "manifest.json"
    manifest_path.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    os.chmod(manifest_path, 0o640)
    print(f"[OK] Déploiement préparé : {bundle}")
    print(f"[OK] {len(applications)} stack(s) générée(s), aucun conteneur applicatif démarré.")
    print("[INFO] Exécuter verify-target.py sur cette VM avant de transférer le dossier.")
    return bundle

def export_bundle(args) -> None:
    os.umask(0o077)
    source = Path(args.directory).resolve()
    manifest = source / "manifest.json"
    if not manifest.is_file():
        fail("manifest.json absent.")
    data = json.loads(manifest.read_text(encoding="utf-8"))
    if data.get("manifest_version") != FORMAT_VERSION:
        fail("Version de manifeste non prise en charge.")
    output = Path(args.output).resolve()
    output.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(output, "w", compression=zipfile.ZIP_DEFLATED) as archive:
        archive.write(manifest, "manifest.json")
        proof = source / "target-verification.json"
        if not proof.is_file():
            fail("Preuve target-verification.json absente. Exécuter verify-target.py avant export.")
        archive.write(proof, "target-verification.json")
        for app in data["applications"]:
            for key in ("compose", "stack_env_example"):
                rel = app[key]
                path = source / rel
                if not path.is_file():
                    fail(f"Fichier requis absent : {rel}")
                archive.write(path, rel)
            # L'archive reçoit une copie expurgée : les secrets sont remplacés par des invites.
            example = source / app["stack_env_example"]
            archive.write(example, app["stack_env"])
    os.chmod(output, 0o600)
    print(f"[OK] Archive exportée sans secrets : {output}")

def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    p = sub.add_parser("prepare")
    p.add_argument("--data-dir", required=True)
    p.add_argument("--profile", required=True)
    p.add_argument("--services", required=True)
    p.set_defaults(func=prepare)
    e = sub.add_parser("export")
    e.add_argument("--directory", required=True)
    e.add_argument("--output", required=True)
    e.set_defaults(func=export_bundle)
    args = parser.parse_args()
    args.func(args)

if __name__ == "__main__":
    main()
