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
                checked.append({"service": app["service"], "path": str(path), "readable": True})
    ports = {"jellyfin":8096,"navidrome":4533,"audiobookshelf":13378,"kavita":5000,"immich":2283,"adguardhome":53,"pihole":53,"technitium":53}
    selected_services = {app["service"] for app in manifest["applications"]}
    selected_ports = sorted({ports[service] for service in selected_services})
    if shutil.which("ss"):
        result = subprocess.run(["ss","-H","-ltn"],capture_output=True,text=True,check=True)
        running = set()
        if shutil.which("docker"):
            containers = subprocess.run(["docker","ps","--format","{{.Names}}"],capture_output=True,text=True,check=True)
            running = set(containers.stdout.splitlines())
        expected_containers = {
            "jellyfin": {"divertissement-jellyfin"},
            "navidrome": {"divertissement-navidrome"},
            "audiobookshelf": {"divertissement-audiobookshelf"},
            "kavita": {"divertissement-kavita"},
            "immich": {"divertissement-immich-server"},
            "adguardhome": {"reseau-adguardhome"}, "pihole": {"reseau-pihole"},
            "technitium": {"reseau-technitium"}
        }
        for service in selected_services:
            port = ports.get(service)
            if port is None: continue
            occupied = any(line.split()[-1].endswith(":"+str(port)) for line in result.stdout.splitlines())
            if occupied and not (running & expected_containers[service]):
                fail(f"Port TCP {port} déjà occupé par un autre service. Vérifier le conflit avant import.")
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
