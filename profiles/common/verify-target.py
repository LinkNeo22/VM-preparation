#!/usr/bin/env python3
"""Vérifie localement les chemins et l'identité de la VM cible."""
import argparse, datetime as dt, hashlib, json, os, shutil, socket, subprocess
from pathlib import Path
from deployment import engine_identity, sha256

def fail(message):
    raise SystemExit(f"[ERREUR] {message}")

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--directory", required=True, help="Dossier de déploiement préparé")
    args = parser.parse_args()
    directory = Path(args.directory).resolve()
    manifest_path = directory / "manifest.json"
    if not manifest_path.is_file():
        fail("manifest.json absent.")
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    if manifest.get("manifest_version") != 1:
        fail("Version de manifeste non prise en charge.")
    actual = engine_identity()
    expected = manifest.get("target", {})
    for key in ("vm_name", "docker_engine_id", "machine_id_sha256"):
        if actual.get(key) != expected.get(key):
            fail(f"Cette machine ne correspond pas à la VM préparée ({key}).")
    checked = []
    for app in manifest.get("applications", []):
        for key, raw in app.get("storage_paths", {}).items():
            for value in raw.split(";"):
                path = Path(value)
                if not path.is_absolute() or not path.is_dir():
                    fail(f"Stockage absent ou non monté pour {app['service']} ({key}) : {value}")
                if not os.access(path, os.R_OK | os.X_OK):
                    fail(f"Stockage illisible : {value}")
                if app["service"] == "netbox" and key in {"NETBOX_MEDIA_DIR", "NETBOX_REPORTS_DIR", "NETBOX_SCRIPTS_DIR"}:
                    metadata = path.stat()
                    if metadata.st_gid != 0 or (metadata.st_mode & 0o030) != 0o030:
                        fail(f"NetBox doit pouvoir écrire via le groupe root (root:root avec écriture groupe) : {value}")
                checked.append({"service": app["service"], "path": str(path), "readable": True, "kind": "directory"})
        for key, raw in app.get("storage_files", {}).items():
            for value in raw.split(";"):
                path = Path(value)
                if not path.is_absolute() or not path.is_file():
                    fail(f"Fichier de stockage absent pour {app['service']} ({key}) : {value}")
                if not os.access(path, os.R_OK):
                    fail(f"Fichier de stockage illisible : {value}")
                checked.append({"service": app["service"], "path": str(path), "readable": True, "kind": "file"})
    service_ports = {
        "jellyfin": [8096], "navidrome": [4533], "audiobookshelf": [13378],
        "kavita": [5000], "immich": [2283], "uptime-kuma": [3001],
        "beszel-hub": [8090], "dozzle": [8888], "netbox": [8085],
        "adguardhome": [53, 3000, 80], "pihole": [53, 80],
        "technitium": [53, 5380, 53443], "unbound": [5335],
        "nginx-proxy-manager": [80, 81, 443], "traefik": [80, 443],
        "romm": [8080],
    }
    selected_services = {app["service"] for app in manifest["applications"]}
    unknown_services = selected_services - service_ports.keys()
    if unknown_services:
        fail(f"Services sans règle de vérification des ports : {sorted(unknown_services)}")
    selected_ports = sorted({port for service in selected_services for port in service_ports[service]})
    if shutil.which("ss"):
        result = subprocess.run(["ss","-H","-ltnu"],capture_output=True,text=True,check=True)
        running = set()
        docker_published_ports = []
        if shutil.which("docker"):
            containers = subprocess.run(["docker","ps","--format","{{.Names}}"],capture_output=True,text=True,check=True)
            running = set(containers.stdout.splitlines())
            published = subprocess.run(["docker","ps","--format","{{.Ports}}"],capture_output=True,text=True,check=True)
            docker_published_ports = published.stdout.splitlines()
        expected_containers = {
            "jellyfin": {"divertissement-jellyfin"},
            "navidrome": {"divertissement-navidrome"},
            "audiobookshelf": {"divertissement-audiobookshelf"},
            "kavita": {"divertissement-kavita"},
            "immich": {"divertissement-immich-server"},
            "romm": {"divertissement-romm", "divertissement-romm-db"},
            "uptime-kuma": {"administration-uptime-kuma"},
            "beszel-hub": {"administration-beszel"},
            "dozzle": {"administration-dozzle"},
            "netbox": {"administration-netbox", "administration-netbox-worker", "administration-netbox-postgres", "administration-netbox-redis", "administration-netbox-redis-cache"},
            "adguardhome": {"reseau-adguardhome"}, "pihole": {"reseau-pihole"},
            "technitium": {"reseau-technitium"}, "unbound": {"reseau-unbound"},
            "nginx-proxy-manager": {"reseau-nginx-proxy-manager"}, "traefik": {"reseau-traefik"}
        }
        for service in selected_services:
            # Pour NetBox, seul le conteneur Web publie 8085. Les dépendances
            # (PostgreSQL/Valkey/worker) ne doivent jamais masquer un conflit.
            allowed_port_owners = {"administration-netbox"} if service == "netbox" else expected_containers[service]
            for port in service_ports[service]:
                occupied_by_host = any(line.split()[-1].endswith(":"+str(port)) for line in result.stdout.splitlines())
                occupied_by_container = any(f":{port}->" in line for line in docker_published_ports)
                if (occupied_by_host or occupied_by_container) and not (running & allowed_port_owners):
                    fail(f"Port TCP/UDP {port} déjà occupé par un autre service. Vérifier le conflit avant import.")
    proof = dict(actual)
    proof.update({"checks_passed":True,"checked_storage":checked,"checked_ports":selected_ports,
                  "manifest_sha256":hashlib.sha256(manifest_path.read_bytes()).hexdigest(),
                  "verified_at":dt.datetime.now(dt.timezone.utc).isoformat()})
    target = directory / "target-verification.json"
    target.write_text(json.dumps(proof,indent=2)+"\n",encoding="utf-8")
    os.chmod(target,0o640)
    print(f"[OK] Identité Docker et {len(checked)} chemin(s) vérifiés.")
    print(f"[OK] Preuve créée : {target}")

if __name__ == "__main__":
    main()
