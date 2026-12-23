#!/usr/bin/env python3
"""Local, provider-neutral VM inventory for the Administration profile."""
from __future__ import annotations
import argparse, fcntl, json, os, re, sys, tempfile, uuid
from datetime import datetime, timezone
from pathlib import Path

SCHEMA_VERSION = 1
PROVIDERS = {"proxmox", "vmware", "hyper-v", "libvirt", "virtualbox", "cloud", "other", "none"}
STATUSES = {"unknown", "online", "offline", "maintenance"}
ID_RE = re.compile(r"^[a-zA-Z0-9][a-zA-Z0-9._-]{0,63}$")
FIELDS = ("name", "role", "provider", "hypervisor", "hypervisor_node", "vm_id", "address", "os", "status", "profiles", "tags", "notes")

class InventoryError(Exception):
    pass

def now():
    return datetime.now(timezone.utc).isoformat(timespec="seconds")

def load(path):
    if not path.exists():
        return {"schema_version": SCHEMA_VERSION, "updated_at": now(), "vms": []}
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise InventoryError(f"Impossible de lire l'inventaire : {exc}") from exc
    if not isinstance(data, dict) or data.get("schema_version") != SCHEMA_VERSION or not isinstance(data.get("vms"), list):
        raise InventoryError("Format d'inventaire invalide ou version non prise en charge.")
    return data

def save(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    data["updated_at"] = now()
    fd, temp_name = tempfile.mkstemp(prefix=".inventory-", dir=path.parent, text=True)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as stream:
            json.dump(data, stream, ensure_ascii=False, indent=2)
            stream.write("\n")
            stream.flush()
            os.fsync(stream.fileno())
        os.chmod(temp_name, 0o600)
        os.replace(temp_name, path)
        os.chmod(path, 0o600)
    finally:
        if os.path.exists(temp_name):
            os.unlink(temp_name)

def validate_id(value):
    if not ID_RE.fullmatch(value):
        raise InventoryError("Identifiant invalide (1 à 64 caractères : lettres, chiffres, . _ -).")

def validate_record(record):
    if not record.get("name") or not isinstance(record["name"], str):
        raise InventoryError("Le nom de la VM est obligatoire.")
    if record.get("provider", "other") not in PROVIDERS:
        raise InventoryError(f"Hyperviseur inconnu : {record.get('provider')}")
    if record.get("status", "unknown") not in STATUSES:
        raise InventoryError(f"État inconnu : {record.get('status')}")
    for key in ("profiles", "tags"):
        if not isinstance(record.get(key, []), list) or not all(isinstance(x, str) for x in record.get(key, [])):
            raise InventoryError(f"{key} doit être une liste de chaînes.")

def main():
    parser = argparse.ArgumentParser(description="Inventaire local des VM, indépendant de l'hyperviseur.")
    parser.add_argument("--file", type=Path, help="Fichier JSON d'inventaire.")
    parser.add_argument("--data-dir", type=Path, default=Path("/var/lib/vm-preparation/administration"))
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("list", help="Lister les VM")
    add = sub.add_parser("add", help="Ajouter une VM")
    add.add_argument("--id")
    add.add_argument("--name", required=True)
    add.add_argument("--role", default="managed")
    add.add_argument("--provider", choices=sorted(PROVIDERS), default="other")
    add.add_argument("--hypervisor", default="")
    add.add_argument("--hypervisor-node", default="")
    add.add_argument("--vm-id", default="")
    add.add_argument("--address", default="")
    add.add_argument("--os", default="")
    add.add_argument("--status", choices=sorted(STATUSES), default="unknown")
    add.add_argument("--profiles", default="")
    add.add_argument("--tags", default="")
    add.add_argument("--notes", default="")
    sub.add_parser("show", help="Afficher une VM").add_argument("id")
    update = sub.add_parser("update", help="Modifier une VM")
    update.add_argument("id")
    for field in FIELDS:
        update.add_argument("--" + field.replace("_", "-"), dest=field)
    remove = sub.add_parser("remove", help="Retirer une entrée, sans agir sur la VM")
    remove.add_argument("id")
    remove.add_argument("--confirm", action="store_true")
    args = parser.parse_args()
    path = args.file or (args.data_dir / "inventory" / "vms.json")
    path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    if args.file is None:
        os.chmod(path.parent, 0o700)
    lock_fd = os.open(path.with_suffix(path.suffix + ".lock"), os.O_CREAT | os.O_RDWR, 0o600)
    try:
        fcntl.flock(lock_fd, fcntl.LOCK_EX)
        data = load(path)
        vms = data["vms"]
        if args.command == "list":
            if not vms:
                print("Inventaire vide.")
            for vm in vms:
                print(f"{vm['id']}\t{vm.get('name','')}\t{vm.get('provider','')}\t{vm.get('status','unknown')}\t{','.join(vm.get('profiles', []))}")
            return 0
        if args.command == "add":
            vm_id = args.id or str(uuid.uuid4())[:8]
            validate_id(vm_id)
            if any(vm["id"] == vm_id for vm in vms):
                raise InventoryError(f"Identifiant déjà présent : {vm_id}")
            record = {"id": vm_id, "created_at": now(), "updated_at": now()}
            for field in FIELDS:
                value = getattr(args, field)
                if field in ("profiles", "tags"):
                    value = [item.strip() for item in value.split(",") if item.strip()]
                record[field] = value
            validate_record(record)
            vms.append(record)
            save(path, data)
            print(f"VM ajoutée : {vm_id}")
            return 0
        vm = next((item for item in vms if item["id"] == args.id), None)
        if vm is None:
            raise InventoryError(f"VM introuvable : {args.id}")
        if args.command == "show":
            print(json.dumps(vm, ensure_ascii=False, indent=2))
            return 0
        if args.command == "update":
            for field in FIELDS:
                value = getattr(args, field)
                if value is not None:
                    if field in ("profiles", "tags"):
                        value = [item.strip() for item in value.split(",") if item.strip()]
                    vm[field] = value
            validate_record(vm)
            vm["updated_at"] = now()
            save(path, data)
            print(f"VM mise à jour : {vm['id']}")
            return 0
        if args.command == "remove":
            if not args.confirm:
                raise InventoryError("Ajout de --confirm requis. Seule l'entrée locale sera supprimée.")
            data["vms"] = [item for item in vms if item["id"] != args.id]
            save(path, data)
            print(f"Entrée retirée : {args.id} (aucune action sur la VM).")
            return 0
    except InventoryError as exc:
        print(f"[ERREUR] {exc}", file=sys.stderr)
        return 2
    finally:
        os.close(lock_fd)
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
