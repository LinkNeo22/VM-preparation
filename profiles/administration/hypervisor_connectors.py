#!/usr/bin/env python3
"""Read-only Proxmox VE and VMware vCenter discovery plus safe inventory import."""
from __future__ import annotations
import argparse, base64, copy, getpass, hashlib, json, os, ssl, sys, urllib.error, urllib.parse, urllib.request
from datetime import datetime, timezone
from pathlib import Path
from inventory import InventoryError, load, save

PROVIDERS = {"proxmox", "vmware", "hyper-v"}
MAX_RESPONSE = 16 * 1024 * 1024

def now():
    return datetime.now(timezone.utc).isoformat(timespec="seconds")

def https_url(value):
    parsed = urllib.parse.urlsplit(value)
    if parsed.scheme != "https" or not parsed.hostname or parsed.username or parsed.password or parsed.query or parsed.fragment:
        raise InventoryError("L'URL doit être HTTPS, contenir un hôte et ne comporter ni identifiants, ni query string, ni fragment.")
    return value.rstrip("/")

class JsonApi:
    def __init__(self, base_url, ca_cert=None, headers=None):
        self.base_url = https_url(base_url)
        self.context = ssl.create_default_context(cafile=str(ca_cert) if ca_cert else None)
        self.headers = {"Accept": "application/json", **(headers or {})}

    def request(self, path, method="GET", headers=None):
        request_headers = dict(self.headers)
        request_headers.update(headers or {})
        request = urllib.request.Request(self.base_url + path, headers=request_headers, method=method)
        try:
            with urllib.request.urlopen(request, context=self.context, timeout=20) as response:
                raw = response.read(MAX_RESPONSE + 1)
                if len(raw) > MAX_RESPONSE:
                    raise InventoryError("Réponse API trop volumineuse (limite 16 Mio).")
                return json.loads(raw.decode("utf-8")) if raw else None
        except urllib.error.HTTPError as exc:
            detail = exc.read(2048).decode("utf-8", "replace")
            raise InventoryError(f"API hyperviseur : HTTP {exc.code} ({detail[:500]}).") from exc
        except (urllib.error.URLError, TimeoutError, ssl.SSLError, UnicodeDecodeError, json.JSONDecodeError) as exc:
            raise InventoryError(f"Connexion/API hyperviseur impossible : {exc}") from exc

def discover_proxmox(args):
    if "@" not in args.token_id or "!" not in args.token_id:
        raise InventoryError("--token-id doit être au format utilisateur@realm!nom-du-token.")
    secret = getpass.getpass("Secret du jeton API Proxmox (saisie masquée) : ")
    if not secret:
        raise InventoryError("Le secret du jeton Proxmox ne peut pas être vide.")
    api = JsonApi(args.url, args.ca_cert, {"Authorization": f"PVEAPIToken={args.token_id}={secret}"})
    nodes_result = api.request("/api2/json/nodes")
    nodes = nodes_result.get("data", []) if isinstance(nodes_result, dict) else []
    vms = []
    for node in nodes:
        node_name = node.get("node")
        if not isinstance(node_name, str) or not node_name:
            continue
        for kind in ("qemu", "lxc"):
            result = api.request(f"/api2/json/nodes/{urllib.parse.quote(node_name, safe='')}/{kind}")
            for item in result.get("data", []) if isinstance(result, dict) else []:
                vmid = str(item.get("vmid", "")).strip()
                if not vmid:
                    continue
                state = item.get("status")
                vms.append({
                    "vm_id": f"{kind}:{vmid}", "name": str(item.get("name") or f"{kind}-{vmid}"),
                    "status": "online" if state == "running" else "offline" if state in ("stopped", "paused") else "unknown",
                    "os": "", "cpu_count": item.get("cpus"), "memory_bytes": item.get("maxmem"),
                    "disk_bytes": item.get("maxdisk"), "hypervisor_node": node_name,
                    "kind": "container" if kind == "lxc" else "virtual-machine"
                })
    return {"schema_version": 1, "provider": "proxmox", "hypervisor": api.base_url, "discovered_at": now(), "vms": vms}

def discover_vmware(args):
    username = args.username or input("Compte vCenter : ").strip()
    password = getpass.getpass("Mot de passe vCenter (saisie masquée) : ")
    if not username or not password:
        raise InventoryError("Le compte et le mot de passe vCenter sont requis.")
    api = JsonApi(args.url, args.ca_cert)
    basic = base64.b64encode(f"{username}:{password}".encode()).decode("ascii")
    session = api.request("/api/session", method="POST", headers={"Authorization": f"Basic {basic}"})
    if not isinstance(session, str) or not session:
        raise InventoryError("vCenter n'a pas retourné de session API valide.")
    api.headers["vmware-api-session-id"] = session
    try:
        result = api.request("/api/vcenter/vm")
    finally:
        # Close the short-lived vCenter session even if inventory retrieval fails.
        try:
            api.request("/api/session", method="DELETE")
        except InventoryError:
            pass
    if not isinstance(result, list):
        raise InventoryError("Format de réponse inattendu pour l'inventaire vCenter.")
    vms = []
    for item in result:
        vm_id = str(item.get("vm", "")).strip()
        if not vm_id:
            continue
        power = item.get("power_state")
        mem = item.get("memory_size_MiB")
        vms.append({
            "vm_id": vm_id, "name": str(item.get("name") or vm_id),
            "status": "online" if power == "POWERED_ON" else "offline" if power == "POWERED_OFF" else "unknown",
            "os": str(item.get("guest_OS") or ""), "cpu_count": item.get("cpu_count"),
            "memory_bytes": mem * 1024 * 1024 if isinstance(mem, int) else None,
            "hypervisor_node": str(item.get("host") or ""), "kind": "virtual-machine"
        })
    return {"schema_version": 1, "provider": "vmware", "hypervisor": api.base_url, "discovered_at": now(), "vms": vms}

def validate_export(data):
    if (not isinstance(data, dict) or data.get("schema_version") != 1
            or not isinstance(data.get("provider"), str) or data.get("provider") not in PROVIDERS
            or not isinstance(data.get("vms"), list)):
        raise InventoryError("Export hyperviseur invalide : version, fournisseur ou liste vms incorrecte.")
    hypervisor = data.get("hypervisor", "")
    if not isinstance(hypervisor, str):
        raise InventoryError("Le champ hypervisor doit être une chaîne.")
    seen_ids = set()
    for item in data["vms"]:
        if not isinstance(item, dict) or not isinstance(item.get("vm_id"), str) or not item["vm_id"].strip() or not isinstance(item.get("name"), str) or not item["name"].strip():
            raise InventoryError("Chaque VM doit posséder un vm_id et un nom texte non vides.")
        vm_id = item["vm_id"].strip()
        if vm_id in seen_ids:
            raise InventoryError(f"VM dupliquée dans l'export : {vm_id}")
        seen_ids.add(vm_id)
        status = item.get("status", "unknown")
        if not isinstance(status, str) or status not in {"unknown", "online", "offline", "maintenance"}:
            raise InventoryError("État de VM invalide dans l'export.")
        for field in ("cpu_count", "memory_bytes", "disk_bytes"):
            value = item.get(field)
            if value is not None and (not isinstance(value, int) or isinstance(value, bool) or value < 0):
                raise InventoryError(f"Ressource invalide dans l'export : {field}.")
    return data

def stable_id(provider, hypervisor, vm_id):
    return "hv-" + hashlib.sha256(f"{provider}\0{hypervisor}\0{vm_id}".encode()).hexdigest()[:12]

def merge_export(inventory, exported):
    exported = validate_export(exported)
    # Work on a deep copy: any conflict or malformed record must leave the
    # caller's inventory untouched, even when it occurs late in the export.
    records = copy.deepcopy(inventory["vms"])
    original_records = inventory["vms"]
    seen = set()
    added = updated = 0
    hypervisor = str(exported.get("hypervisor") or "")
    for source in exported["vms"]:
        vm_id = source["vm_id"].strip()
        key = (exported["provider"], hypervisor, vm_id)
        if key in seen:
            raise InventoryError(f"VM dupliquée dans l'export : {vm_id}")
        seen.add(key)
        matches = [vm for vm in records if (vm.get("provider"), vm.get("hypervisor"), vm.get("vm_id")) == key]
        if not matches:
            matches = [vm for vm in records if vm.get("provider") == key[0]
                       and vm.get("vm_id") == vm_id and not vm.get("hypervisor")]
        if len(matches) > 1:
            raise InventoryError(f"Plusieurs entrées locales correspondent à {vm_id}; corriger l'inventaire avant synchronisation.")
        if matches:
            record = matches[0]
            updated += 1
        else:
            record = {"id": stable_id(*key), "created_at": now(), "role": "managed", "address": "",
                      "profiles": [], "tags": ["discovered"], "notes": ""}
            if any(vm.get("id") == record["id"] for vm in records):
                raise InventoryError(f"Collision d'identifiant local pour {vm_id}; aucune modification effectuée.")
            records.append(record)
            added += 1
        record.update({
            "name": source["name"].strip(), "provider": exported["provider"], "hypervisor": hypervisor,
            "hypervisor_node": str(source.get("hypervisor_node") or ""), "vm_id": vm_id,
            "os": str(source.get("os") or ""), "status": source.get("status", "unknown"),
            "last_seen_at": exported.get("discovered_at") or now(), "updated_at": now()
        })
        if source.get("kind"):
            record["kind"] = str(source["kind"])
        for field in ("cpu_count", "memory_bytes", "disk_bytes"):
            value = source.get(field)
            if value is not None:
                record[field] = value
    inventory["vms"] = records
    return added, updated

def main():
    parser = argparse.ArgumentParser(description="Connecteurs hyperviseurs en lecture seule pour l'inventaire Administration.")
    parser.add_argument("--data-dir", type=Path, default=Path("/var/lib/vm-preparation/administration"))
    sub = parser.add_subparsers(dest="command", required=True)
    prox = sub.add_parser("proxmox", help="Découvrir les VM QEMU et conteneurs LXC Proxmox VE.")
    prox.add_argument("--url", required=True); prox.add_argument("--token-id", required=True)
    prox.add_argument("--ca-cert", type=Path); prox.set_defaults(discover=discover_proxmox)
    vmw = sub.add_parser("vmware", help="Découvrir les VM d'un vCenter via l'API vSphere.")
    vmw.add_argument("--url", required=True); vmw.add_argument("--username"); vmw.add_argument("--ca-cert", type=Path)
    vmw.set_defaults(discover=discover_vmware)
    imp = sub.add_parser("import-json", help="Importer un export Proxmox, vCenter ou Hyper-V.")
    imp.add_argument("--input", type=Path, required=True); imp.add_argument("--apply", action="store_true")
    args = parser.parse_args()
    try:
        if args.command in ("proxmox", "vmware"):
            print(json.dumps(validate_export(args.discover(args)), ensure_ascii=False, indent=2))
            return 0
        exported = validate_export(json.loads(args.input.read_text(encoding="utf-8")))
        path = args.data_dir / "inventory" / "vms.json"
        if not args.apply:
            preview = json.loads(json.dumps(load(path)))
            added, updated = merge_export(preview, exported)
            print(f"Simulation : {added} VM à ajouter, {updated} VM à actualiser. Aucune écriture effectuée.")
            return 0
        import fcntl
        path.parent.mkdir(parents=True, exist_ok=True, mode=0o700); os.chmod(path.parent, 0o700)
        fd = os.open(path.with_suffix(path.suffix + ".lock"), os.O_CREAT | os.O_RDWR, 0o600)
        try:
            fcntl.flock(fd, fcntl.LOCK_EX)
            current = load(path); added, updated = merge_export(current, exported); save(path, current)
        finally:
            os.close(fd)
        print(f"Inventaire actualisé : {added} VM ajoutée(s), {updated} VM mise(s) à jour.")
        return 0
    except (InventoryError, OSError, json.JSONDecodeError) as exc:
        print(f"[ERREUR] {exc}", file=sys.stderr); return 2

if __name__ == "__main__":
    raise SystemExit(main())
