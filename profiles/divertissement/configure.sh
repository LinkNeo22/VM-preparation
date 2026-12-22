#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PROFILE_STATE_DIR="/etc/vm-preparation/profiles/divertissement"
CONFIG_FILE="$PROFILE_STATE_DIR/config.env"
API_KEY_FILE="$PROFILE_STATE_DIR/portainer-api-key"
JELLYFIN_MEDIA_DIR=""
NAVIDROME_MUSIC_DIR=""
AUDIOBOOKSHELF_LIBRARY_DIR=""
KAVITA_LIBRARY_DIR=""
IMMICH_UPLOAD_DIR=""
IMMICH_DB_DIR=""
IMMICH_EXTERNAL_LIBRARY_DIR=""
IMMICH_DB_PASSWORD=""
DATA_DIR=""
BIND_ADDRESS=""
PORTAINER_URL=""
ENDPOINT_ID=""
CA_CERT=""
SERVICES="jellyfin"
PUID="${SUDO_UID:-1000}"
PGID="${SUDO_GID:-1000}"
TZ="Europe/Paris"
FORCE_CONFIG=0
CONFIRM_CREATE_DATA_DIRS=0

usage() {
  echo "Usage: sudo bash configure.sh --portainer-url HTTPS_URL --endpoint-id ID --data-dir PATH [--confirm-create-data-dirs] [options]"
}
die() { echo "[ERREUR] $*" >&2; exit 1; }
log() { echo "[INFO] $*"; }

while (($#)); do
  case "$1" in
    --jellyfin-media-dir) (($# >= 2)) || die "Valeur manquante"; if [[ -n "${JELLYFIN_MEDIA_DIR}" ]]; then JELLYFIN_MEDIA_DIR+=";$2"; else JELLYFIN_MEDIA_DIR="$2"; fi; shift 2 ;;
    --navidrome-music-dir) (($# >= 2)) || die "Valeur manquante"; if [[ -n "${NAVIDROME_MUSIC_DIR}" ]]; then NAVIDROME_MUSIC_DIR+=";$2"; else NAVIDROME_MUSIC_DIR="$2"; fi; shift 2 ;;
    --audiobookshelf-library-dir) (($# >= 2)) || die "Valeur manquante"; if [[ -n "${AUDIOBOOKSHELF_LIBRARY_DIR}" ]]; then AUDIOBOOKSHELF_LIBRARY_DIR+=";$2"; else AUDIOBOOKSHELF_LIBRARY_DIR="$2"; fi; shift 2 ;;
    --kavita-library-dir) (($# >= 2)) || die "Valeur manquante"; if [[ -n "${KAVITA_LIBRARY_DIR}" ]]; then KAVITA_LIBRARY_DIR+=";$2"; else KAVITA_LIBRARY_DIR="$2"; fi; shift 2 ;;
    --immich-upload-dir) (($# >= 2)) || die "Valeur manquante"; IMMICH_UPLOAD_DIR="$2"; shift 2 ;;
    --immich-db-dir) (($# >= 2)) || die "Valeur manquante"; IMMICH_DB_DIR="$2"; shift 2 ;;
    --immich-external-library-dir) (($# >= 2)) || die "Valeur manquante"; if [[ -n "$IMMICH_EXTERNAL_LIBRARY_DIR" ]]; then IMMICH_EXTERNAL_LIBRARY_DIR+=";$2"; else IMMICH_EXTERNAL_LIBRARY_DIR="$2"; fi; shift 2 ;;
    --data-dir) (($# >= 2)) || die "Valeur manquante"; DATA_DIR="$2"; shift 2 ;;
    --bind) (($# >= 2)) || die "Valeur manquante"; BIND_ADDRESS="$2"; shift 2 ;;
    --services) (($# >= 2)) || die "Valeur manquante"; SERVICES="$2"; shift 2 ;;
    --portainer-url) (($# >= 2)) || die "Valeur manquante"; PORTAINER_URL="$2"; shift 2 ;;
    --endpoint-id) (($# >= 2)) || die "Valeur manquante"; ENDPOINT_ID="$2"; shift 2 ;;
    --ca-cert) (($# >= 2)) || die "Valeur manquante"; CA_CERT="$2"; shift 2 ;;
    --puid) (($# >= 2)) || die "Valeur manquante"; PUID="$2"; shift 2 ;;
    --pgid) (($# >= 2)) || die "Valeur manquante"; PGID="$2"; shift 2 ;;
    --tz) (($# >= 2)) || die "Valeur manquante"; TZ="$2"; shift 2 ;;
    --force-config) FORCE_CONFIG=1; shift ;;
    --confirm-create-data-dirs) CONFIRM_CREATE_DATA_DIRS=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "Option inconnue : $1" ;;
  esac
done

[[ "$EUID" -eq 0 ]] || die "Exécuter avec sudo."
validate_simple_path() {
  python3 - "$1" "$2" <<'PY'
import sys
path, label = sys.argv[1:]
allowed = set("/_.- ")
if not path.startswith("/") or any(not (char.isalnum() or char in allowed) for char in path):
    raise SystemExit(f"{label} doit être un chemin absolu composé de lettres, chiffres, espaces, /, _, . et - : {path}")
PY
}
validate_simple_path "$DATA_DIR" DATA_DIR
for key in JELLYFIN_MEDIA_DIR NAVIDROME_MUSIC_DIR AUDIOBOOKSHELF_LIBRARY_DIR KAVITA_LIBRARY_DIR IMMICH_UPLOAD_DIR IMMICH_DB_DIR IMMICH_EXTERNAL_LIBRARY_DIR; do
  value="${!key}"
  [[ -z "$value" ]] && continue
  IFS=';' read -r -a path_list <<< "$value"
  for library_path in "${path_list[@]}"; do
    validate_simple_path "$library_path" "$key"
  done
done
[[ "$PORTAINER_URL" =~ ^https://[^[:space:]]+$ ]] || die "PORTAINER_URL doit utiliser HTTPS."
PORTAINER_URL="${PORTAINER_URL%/}"
[[ "$ENDPOINT_ID" =~ ^[0-9]+$ ]] || die "ENDPOINT_ID doit être numérique."
[[ "$SERVICES" =~ ^(jellyfin|navidrome|audiobookshelf|kavita|immich)(,(jellyfin|navidrome|audiobookshelf|kavita|immich))*$ ]] || die "Liste de services invalide."
[[ "$PUID" =~ ^[0-9]+$ && "$PGID" =~ ^[0-9]+$ ]] || die "PUID/PGID invalides."
[[ "$TZ" =~ ^[A-Za-z0-9_+/-]+$ ]] || die "Fuseau horaire invalide."
[[ -z "$CA_CERT" || -r "$CA_CERT" ]] || die "Certificat CA absent ou illisible."
command -v python3 >/dev/null 2>&1 || die "python3 est requis."
check_directory_access() {
  local uid="$1" gid="$2" mode="$3" path="$4" label="$5"
  python3 - "$uid" "$gid" "$mode" "$path" "$label" <<'PY'
import os, sys
uid, gid, mode = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3]
path, label = sys.argv[4], sys.argv[5]
pid = os.fork()
if pid == 0:
    try:
        os.setgroups([])
        os.setgid(gid)
        os.setuid(uid)
        required = os.R_OK | os.X_OK
        if mode == "write":
            required |= os.W_OK
        if not os.access(path, required):
            raise PermissionError(f"{path} n'est pas accessible en mode {mode} pour UID:GID {uid}:{gid}")
        os._exit(0)
    except Exception as exc:
        print(f"Permissions insuffisantes pour {label} : {exc}", file=sys.stderr)
        os._exit(1)
_, status = os.waitpid(pid, 0)
if status != 0:
    raise SystemExit(1)
PY
}

for service in ${SERVICES//,/ }; do
  case "$service" in
    jellyfin) value="$JELLYFIN_MEDIA_DIR" ;;
    navidrome) value="$NAVIDROME_MUSIC_DIR" ;;
    audiobookshelf) value="$AUDIOBOOKSHELF_LIBRARY_DIR" ;;
    kavita) value="$KAVITA_LIBRARY_DIR" ;;
    immich) value="$IMMICH_UPLOAD_DIR"; db_value="$IMMICH_DB_DIR" ;;
  esac
  [[ -n "$value" ]] || die "Le stockage de $service est absent."
  IFS=';' read -r -a library_paths <<< "$value"
  for library_path in "${library_paths[@]}"; do
    [[ -d "$library_path" ]] || die "Le dossier de bibliothèque est absent ou non monté : $library_path"
    python3 - "$DATA_DIR" "$library_path" <<'PY'
import os, sys
data, library = map(os.path.realpath, sys.argv[1:])
if os.path.commonpath((data, library)) in (data, library):
    raise SystemExit(f"Le dossier de bibliothèque {library} ne doit pas chevaucher DATA_DIR {data}.")
PY
    if [[ "$service" != "immich" ]]; then
      check_directory_access "$PUID" "$PGID" read "$library_path" "$service"
    else
      check_directory_access "$PUID" "$PGID" write "$library_path" "stockage d'import Immich"
    fi
  done
  if [[ "$service" == "immich" ]]; then
    if [[ -n "$IMMICH_EXTERNAL_LIBRARY_DIR" ]]; then
      IFS=';' read -r -a external_paths <<< "$IMMICH_EXTERNAL_LIBRARY_DIR"
      for library_path in "${external_paths[@]}"; do
        [[ -d "$library_path" ]] || die "Bibliothèque externe Immich absente : $library_path"
        python3 - "$IMMICH_UPLOAD_DIR" "$IMMICH_DB_DIR" "$library_path" <<'PY'
import os, sys
upload, database, external = map(os.path.realpath, sys.argv[1:])
for root in (upload, database):
    if os.path.commonpath((root, external)) in (root, external):
        raise SystemExit(f"La bibliothèque externe {external} doit être distincte des stockages Immich {root}.")
PY
        check_directory_access "$PUID" "$PGID" read "$library_path" "bibliothèque externe Immich"
      done
    fi
    [[ -n "$db_value" && -d "$db_value" ]] || die "Le dossier de base PostgreSQL Immich doit exister : $db_value"
    check_directory_access 999 999 write "$db_value" "base PostgreSQL Immich (UID:GID 999:999)"
    command -v findmnt >/dev/null 2>&1 || die "findmnt est requis pour vérifier le stockage PostgreSQL."
    db_fs="$(findmnt -n -o FSTYPE -T "$db_value" 2>/dev/null || true)"
    [[ -n "$db_fs" && ! "$db_fs" =~ ^(nfs|nfs4|cifs|smb3|sshfs|ceph|fuse[.]sshfs)$ ]] || die "La base Immich doit utiliser un système de fichiers local, pas un partage réseau (détecté : ${db_fs:-inconnu})."
    python3 - "$value" "$db_value" "$DATA_DIR" <<'PY'
import os, sys
upload, database, data = map(os.path.realpath, sys.argv[1:])
def overlaps(a, b):
    return os.path.commonpath((a, b)) in (a, b)
if overlaps(upload, database):
    raise SystemExit("Les dossiers Immich upload et PostgreSQL doivent être distincts et ne pas être imbriqués.")
if overlaps(data, database):
    raise SystemExit("Le dossier PostgreSQL Immich doit être séparé du dossier DATA_DIR du profil.")
PY
  fi
done

if [[ -n "$BIND_ADDRESS" ]]; then
  python3 - "$BIND_ADDRESS" <<'PY'
import ipaddress, sys
try:
    ip = ipaddress.ip_address(sys.argv[1])
    if ip.version != 4 or ip.is_unspecified or ip.is_multicast or ip.is_loopback:
        raise ValueError()
except ValueError:
    raise SystemExit("BIND_ADDRESS doit être une IPv4 LAN utilisable ou vide.")
PY
  command -v ip >/dev/null 2>&1 || die "iproute2 est requis pour vérifier l'adresse fournie."
  ip -o -4 addr show | awk '{split($4,a,"/"); print a[1]}' | grep -Fxq "$BIND_ADDRESS" || die "$BIND_ADDRESS n'est pas attribuée à cette VM."
fi

if [[ -r "$DATA_DIR/.env" ]]; then
  IMMICH_DB_PASSWORD="$(sed -n "s/^DB_PASSWORD=//p" "$DATA_DIR/.env" | head -n1)"
  [[ -n "$IMMICH_UPLOAD_DIR" ]] || IMMICH_UPLOAD_DIR="$(sed -n 's/^IMMICH_UPLOAD_DIR="//; s/"$//' "$DATA_DIR/.env" | head -n1)"
  [[ -n "$IMMICH_DB_DIR" ]] || IMMICH_DB_DIR="$(sed -n 's/^IMMICH_DB_DIR="//; s/"$//' "$DATA_DIR/.env" | head -n1)"
  [[ -n "$IMMICH_EXTERNAL_LIBRARY_DIR" ]] || IMMICH_EXTERNAL_LIBRARY_DIR="$(sed -n 's/^IMMICH_EXTERNAL_LIBRARY_DIR="//; s/"$//' "$DATA_DIR/.env" | head -n1)"
fi
if [[ "$SERVICES" == *immich* ]]; then
  if [[ -z "$IMMICH_DB_PASSWORD" ]]; then command -v openssl >/dev/null 2>&1 || die "openssl est requis pour générer le secret PostgreSQL Immich."; IMMICH_DB_PASSWORD="$(openssl rand -hex 24)"; fi
fi
if [[ -n "$IMMICH_DB_PASSWORD" ]]; then
  [[ "$IMMICH_DB_PASSWORD" =~ ^[A-Za-z0-9]{32,}$ ]] || die "Le secret PostgreSQL Immich existant est invalide."
fi
env_content="$(printf 'JELLYFIN_MEDIA_DIR="%s"\nNAVIDROME_MUSIC_DIR="%s"\nAUDIOBOOKSHELF_LIBRARY_DIR="%s"\nKAVITA_LIBRARY_DIR="%s"\nIMMICH_EXTERNAL_LIBRARY_DIR="%s"\nDATA_DIR="%s"\nBIND_ADDRESS=%s\nPUID=%s\nPGID=%s\nTZ=%s\nJELLYFIN_IMAGE=jellyfin/jellyfin:12.4\nNAVIDROME_IMAGE=navidrome/navidrome:0.65.0\nAUDIOBOOKSHELF_IMAGE=ghcr.io/advplyr/audiobookshelf:2.39.0\nKAVITA_IMAGE=ghcr.io/kareadita/kavita:0.9.2\n' "$JELLYFIN_MEDIA_DIR" "$NAVIDROME_MUSIC_DIR" "$AUDIOBOOKSHELF_LIBRARY_DIR" "$KAVITA_LIBRARY_DIR" "$IMMICH_EXTERNAL_LIBRARY_DIR" "$DATA_DIR" "$BIND_ADDRESS" "$PUID" "$PGID" "$TZ")"
if [[ -n "$IMMICH_DB_PASSWORD" ]]; then
  env_content+="IMMICH_UPLOAD_DIR=\"$IMMICH_UPLOAD_DIR\"
IMMICH_DB_DIR=\"$IMMICH_DB_DIR\"
DB_PASSWORD=$IMMICH_DB_PASSWORD
DB_USERNAME=postgres
DB_DATABASE_NAME=immich
IMMICH_VERSION=v4
"
  env_mode=0600
else env_mode=0640; fi
config_content=""
for key in SERVICES PORTAINER_URL ENDPOINT_ID CA_CERT JELLYFIN_MEDIA_DIR NAVIDROME_MUSIC_DIR AUDIOBOOKSHELF_LIBRARY_DIR KAVITA_LIBRARY_DIR IMMICH_UPLOAD_DIR IMMICH_DB_DIR IMMICH_EXTERNAL_LIBRARY_DIR DATA_DIR BIND_ADDRESS PUID PGID TZ API_KEY_FILE; do
  value="${!key:-}"
  printf -v quoted '%q' "$value"
  config_content+="$key=$quoted"$'\n'
done

render_compose() {
  local service="$1" source_file="$2" library_paths="$3" mount_base="$4"
  python3 - "$source_file" "$service" "$library_paths" "$mount_base" <<'PY'
import json, sys
source_file, service, raw_paths, mount_base = sys.argv[1:]
with open(source_file, encoding="utf-8") as handle:
    content = handle.read()
start = "      # VM_PREPARATION_LIBRARY_MOUNTS_START"
end = "      # VM_PREPARATION_LIBRARY_MOUNTS_END"
if start not in content or end not in content or content.index(start) >= content.index(end):
    raise SystemExit(f"Marqueurs de montages absents ou invalides dans {source_file}")
paths = [path for path in raw_paths.split(";") if path]
mounts = []
for index, path in enumerate(paths, start=1):
    if service == "immich":
        target = f"{mount_base}/library-{index}"
    elif index == 1:
        target = mount_base
    else:
        target = f"{mount_base}/library-{index}"
    mounts.extend([
        "      - type: bind",
        f"        source: {json.dumps(path, ensure_ascii=False)}",
        f"        target: {target}",
        "        read_only: true",
    ])
replacement = start
if mounts:
    replacement += "\n" + "\n".join(mounts)
replacement += "\n" + end
content = content.replace(start + "\n" + end, replacement, 1)
print(content, end="")
PY
}
preflight_target() {
  local target="$1" content="$2"
  if [[ -e "$target" ]] && ! cmp -s <(printf '%s' "$content") "$target" && (( FORCE_CONFIG == 0 )); then
    die "$target existe et diffère. Utiliser --force-config après sauvegarde."
  fi
}
preflight_target "$DATA_DIR/.env" "$env_content"
preflight_target "$CONFIG_FILE" "$config_content"
for service in ${SERVICES//,/ }; do
  target_file="$DATA_DIR/stacks/$service/compose.yaml"
  source_file="$SCRIPT_DIR/stacks/$service/compose.yaml"
  [[ -r "$source_file" ]] || die "Compose source absent : $source_file"
  case "$service" in
    jellyfin) library_paths="$JELLYFIN_MEDIA_DIR"; mount_base="/media" ;;
    navidrome) library_paths="$NAVIDROME_MUSIC_DIR"; mount_base="/music" ;;
    audiobookshelf) library_paths="$AUDIOBOOKSHELF_LIBRARY_DIR"; mount_base="/library" ;;
    kavita) library_paths="$KAVITA_LIBRARY_DIR"; mount_base="/library" ;;
    immich) library_paths="$IMMICH_EXTERNAL_LIBRARY_DIR"; mount_base="/external" ;;
  esac
  compose_content="$(render_compose "$service" "$source_file" "$library_paths" "$mount_base")"
  if [[ -e "$target_file" ]] && ! cmp -s <(printf '%s' "$compose_content") "$target_file" && (( FORCE_CONFIG == 0 )); then
    die "$target_file diffère du Compose généré. Utiliser --force-config après vérification."
  fi
  case "$service" in
    jellyfin) dirs=("$DATA_DIR/jellyfin/config" "$DATA_DIR/jellyfin/cache") ;;
    navidrome) dirs=("$DATA_DIR/navidrome") ;;
    audiobookshelf) dirs=("$DATA_DIR/audiobookshelf/config" "$DATA_DIR/audiobookshelf/metadata") ;;
    kavita) dirs=("$DATA_DIR/kavita") ;;
    immich) dirs=("$DATA_DIR/immich/cache") ;;
  esac
  for dir in "${dirs[@]}"; do
    [[ ! -e "$dir" || -d "$dir" ]] || die "$dir existe mais n'est pas un dossier."
  done
done

write_file() {
  local target="$1" content="$2" mode="$3" force="$4" tmp backup
  if [[ -e "$target" ]] && cmp -s <(printf '%s' "$content") "$target"; then
    log "Configuration identique conservée : $target"
    return
  fi
  if [[ -e "$target" && "$force" != "1" ]]; then
    die "$target existe et diffère. Utiliser --force-config après sauvegarde."
  fi
  if [[ -e "$target" ]]; then
    backup="$target.$(date +%Y%m%d-%H%M%S)-$$.bak"
    cp -a "$target" "$backup"
    log "Sauvegarde créée : $backup"
  fi
  tmp="$(mktemp "$(dirname "$target")/.tmp.XXXXXX")"
  printf '%s' "$content" > "$tmp"
  chmod "$mode" "$tmp"
  mv -f "$tmp" "$target"
}

install -d -m 0700 "$PROFILE_STATE_DIR"
dirs_to_create=()
[[ -d "$DATA_DIR" ]] || dirs_to_create+=("$DATA_DIR")
[[ -d "$DATA_DIR/stacks" ]] || dirs_to_create+=("$DATA_DIR/stacks")
for service in ${SERVICES//,/ }; do
  [[ -d "$DATA_DIR/stacks/$service" ]] || dirs_to_create+=("$DATA_DIR/stacks/$service")
  case "$service" in
    jellyfin) dirs=("$DATA_DIR/jellyfin/config" "$DATA_DIR/jellyfin/cache") ;;
    navidrome) dirs=("$DATA_DIR/navidrome") ;;
    audiobookshelf) dirs=("$DATA_DIR/audiobookshelf/config" "$DATA_DIR/audiobookshelf/metadata") ;;
    kavita) dirs=("$DATA_DIR/kavita") ;;
    immich) dirs=("$DATA_DIR/immich/cache") ;;
  esac
  for dir in "${dirs[@]}"; do [[ -d "$dir" ]] || dirs_to_create+=("$dir"); done
done
if (("${#dirs_to_create[@]}" > 0)); then
  printf '[INFO] Répertoires qui seront créés :\n'
  printf '  - %s\n' "${dirs_to_create[@]}"
  if (( CONFIRM_CREATE_DATA_DIRS == 0 )); then
    if [[ -t 0 ]]; then
      read -r -p "Autoriser leur création sans modifier les dossiers existants ? [o/N] " answer
      [[ "${answer,,}" == "o" || "${answer,,}" == "oui" ]] || die "Création des répertoires annulée."
    else
      die "Des répertoires persistants manquent. Ajouter --confirm-create-data-dirs après vérification."
    fi
  fi
fi
if [[ ! -d "$DATA_DIR" ]]; then
  install -d -m 0750 -o "$PUID" -g "$PGID" "$DATA_DIR"
else
  check_directory_access "$PUID" "$PGID" read "$DATA_DIR" "racine DATA_DIR"
fi
[[ -d "$DATA_DIR/stacks" ]] || install -d -m 0750 "$DATA_DIR/stacks"
for service in ${SERVICES//,/ }; do
  [[ -d "$DATA_DIR/stacks/$service" ]] || install -d -m 0750 "$DATA_DIR/stacks/$service"
  case "$service" in
    jellyfin) dirs=("$DATA_DIR/jellyfin/config" "$DATA_DIR/jellyfin/cache") ;;
    navidrome) dirs=("$DATA_DIR/navidrome") ;;
    audiobookshelf) dirs=("$DATA_DIR/audiobookshelf/config" "$DATA_DIR/audiobookshelf/metadata") ;;
    kavita) dirs=("$DATA_DIR/kavita") ;;
    immich) dirs=("$DATA_DIR/immich/cache") ;;
  esac
  for dir in "${dirs[@]}"; do
    if [[ ! -d "$dir" ]]; then install -d -m 0750 -o "$PUID" -g "$PGID" "$dir"; fi
  done
done
for service in ${SERVICES//,/ }; do
  case "$service" in
    jellyfin) dirs=("$DATA_DIR/jellyfin/config" "$DATA_DIR/jellyfin/cache") ;;
    navidrome) dirs=("$DATA_DIR/navidrome") ;;
    audiobookshelf) dirs=("$DATA_DIR/audiobookshelf/config" "$DATA_DIR/audiobookshelf/metadata") ;;
    kavita) dirs=("$DATA_DIR/kavita") ;;
    immich) dirs=("$DATA_DIR/immich/cache") ;;
  esac
  for dir in "${dirs[@]}"; do check_directory_access "$PUID" "$PGID" write "$dir" "$service données persistantes"; done
done

write_file "$DATA_DIR/.env" "$env_content" "$env_mode" "$FORCE_CONFIG"
if [[ -n "$IMMICH_DB_PASSWORD" ]]; then chmod 0600 "$DATA_DIR/.env"; fi
for service in ${SERVICES//,/ }; do
  source_file="$SCRIPT_DIR/stacks/$service/compose.yaml"
  target_file="$DATA_DIR/stacks/$service/compose.yaml"
  case "$service" in
    jellyfin) library_paths="$JELLYFIN_MEDIA_DIR"; mount_base="/media" ;;
    navidrome) library_paths="$NAVIDROME_MUSIC_DIR"; mount_base="/music" ;;
    audiobookshelf) library_paths="$AUDIOBOOKSHELF_LIBRARY_DIR"; mount_base="/library" ;;
    kavita) library_paths="$KAVITA_LIBRARY_DIR"; mount_base="/library" ;;
    immich) library_paths="$IMMICH_EXTERNAL_LIBRARY_DIR"; mount_base="/external" ;;
  esac
  compose_content="$(render_compose "$service" "$source_file" "$library_paths" "$mount_base")"
  write_file "$target_file" "$compose_content" 0640 "$FORCE_CONFIG"
done
write_file "$CONFIG_FILE" "$config_content" 0600 "$FORCE_CONFIG"
chmod 0750 "$PROFILE_STATE_DIR"
log "Préparation locale terminée. Aucun conteneur n'a été créé ou supprimé."

[[ "$DATA_DIR" = /* && "$DATA_DIR" =~ $path_regex ]] || die "DATA_DIR doit être choisi et être un chemin absolu avec des caractères simples."
for key in JELLYFIN_MEDIA_DIR NAVIDROME_MUSIC_DIR AUDIOBOOKSHELF_LIBRARY_DIR KAVITA_LIBRARY_DIR IMMICH_UPLOAD_DIR IMMICH_DB_DIR IMMICH_EXTERNAL_LIBRARY_DIR; do
  value="${!key}"
  [[ -z "$value" ]] && continue
  IFS=';' read -r -a path_list <<< "$value"
  for library_path in "${path_list[@]}"; do
    [[ "$library_path" =~ $path_regex ]] || die "$key contient un chemin invalide : $library_path"
  done
done
[[ "$PORTAINER_URL" =~ ^https://[^[:space:]]+$ ]] || die "PORTAINER_URL doit utiliser HTTPS."
PORTAINER_URL="${PORTAINER_URL%/}"
[[ "$ENDPOINT_ID" =~ ^[0-9]+$ ]] || die "ENDPOINT_ID doit être numérique."
[[ "$SERVICES" =~ ^(jellyfin|navidrome|audiobookshelf|kavita|immich)(,(jellyfin|navidrome|audiobookshelf|kavita|immich))*$ ]] || die "Liste de services invalide."
[[ "$PUID" =~ ^[0-9]+$ && "$PGID" =~ ^[0-9]+$ ]] || die "PUID/PGID invalides."
[[ "$TZ" =~ ^[A-Za-z0-9_+/-]+$ ]] || die "Fuseau horaire invalide."
[[ -z "$CA_CERT" || -r "$CA_CERT" ]] || die "Certificat CA absent ou illisible."
command -v python3 >/dev/null 2>&1 || die "python3 est requis."
check_directory_access() {
  local uid="$1" gid="$2" mode="$3" path="$4" label="$5"
  python3 - "$uid" "$gid" "$mode" "$path" "$label" <<'PY'
import os, sys
uid, gid, mode = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3]
path, label = sys.argv[4], sys.argv[5]
pid = os.fork()
if pid == 0:
    try:
        os.setgroups([])
        os.setgid(gid)
        os.setuid(uid)
        required = os.R_OK | os.X_OK
        if mode == "write":
            required |= os.W_OK
        if not os.access(path, required):
            raise PermissionError(f"{path} n'est pas accessible en mode {mode} pour UID:GID {uid}:{gid}")
        os._exit(0)
    except Exception as exc:
        print(f"Permissions insuffisantes pour {label} : {exc}", file=sys.stderr)
        os._exit(1)
_, status = os.waitpid(pid, 0)
if status != 0:
    raise SystemExit(1)
PY
}

for service in ${SERVICES//,/ }; do
  case "$service" in
    jellyfin) value="$JELLYFIN_MEDIA_DIR" ;;
    navidrome) value="$NAVIDROME_MUSIC_DIR" ;;
    audiobookshelf) value="$AUDIOBOOKSHELF_LIBRARY_DIR" ;;
    kavita) value="$KAVITA_LIBRARY_DIR" ;;
    immich) value="$IMMICH_UPLOAD_DIR"; db_value="$IMMICH_DB_DIR" ;;
  esac
  [[ -n "$value" ]] || die "Le stockage de $service est absent."
  IFS=';' read -r -a library_paths <<< "$value"
  for library_path in "${library_paths[@]}"; do
    [[ -d "$library_path" ]] || die "Le dossier de bibliothèque est absent ou non monté : $library_path"
    python3 - "$DATA_DIR" "$library_path" <<'PY'
import os, sys
data, library = map(os.path.realpath, sys.argv[1:])
if os.path.commonpath((data, library)) in (data, library):
    raise SystemExit(f"Le dossier de bibliothèque {library} ne doit pas chevaucher DATA_DIR {data}.")
PY
    if [[ "$service" != "immich" ]]; then
      check_directory_access "$PUID" "$PGID" read "$library_path" "$service"
    else
      check_directory_access "$PUID" "$PGID" write "$library_path" "stockage d'import Immich"
    fi
  done
  if [[ "$service" == "immich" ]]; then
    if [[ -n "$IMMICH_EXTERNAL_LIBRARY_DIR" ]]; then
      IFS=';' read -r -a external_paths <<< "$IMMICH_EXTERNAL_LIBRARY_DIR"
      for library_path in "${external_paths[@]}"; do
        [[ -d "$library_path" ]] || die "Bibliothèque externe Immich absente : $library_path"
        python3 - "$IMMICH_UPLOAD_DIR" "$IMMICH_DB_DIR" "$library_path" <<'PY'
import os, sys
upload, database, external = map(os.path.realpath, sys.argv[1:])
for root in (upload, database):
    if os.path.commonpath((root, external)) in (root, external):
        raise SystemExit(f"La bibliothèque externe {external} doit être distincte des stockages Immich {root}.")
PY
        check_directory_access "$PUID" "$PGID" read "$library_path" "bibliothèque externe Immich"
      done
    fi
    [[ -n "$db_value" && -d "$db_value" ]] || die "Le dossier de base PostgreSQL Immich doit exister : $db_value"
    check_directory_access 999 999 write "$db_value" "base PostgreSQL Immich (UID:GID 999:999)"
    command -v findmnt >/dev/null 2>&1 || die "findmnt est requis pour vérifier le stockage PostgreSQL."
    db_fs="$(findmnt -n -o FSTYPE -T "$db_value" 2>/dev/null || true)"
    [[ -n "$db_fs" && ! "$db_fs" =~ ^(nfs|nfs4|cifs|smb3|sshfs|ceph|fuse[.]sshfs)$ ]] || die "La base Immich doit utiliser un système de fichiers local, pas un partage réseau (détecté : ${db_fs:-inconnu})."
    python3 - "$value" "$db_value" "$DATA_DIR" <<'PY'
import os, sys
upload, database, data = map(os.path.realpath, sys.argv[1:])
def overlaps(a, b):
    return os.path.commonpath((a, b)) in (a, b)
if overlaps(upload, database):
    raise SystemExit("Les dossiers Immich upload et PostgreSQL doivent être distincts et ne pas être imbriqués.")
if overlaps(data, database):
    raise SystemExit("Le dossier PostgreSQL Immich doit être séparé du dossier DATA_DIR du profil.")
PY
  fi
done

if [[ -n "$BIND_ADDRESS" ]]; then
  python3 - "$BIND_ADDRESS" <<'PY'
import ipaddress, sys
try:
    ip = ipaddress.ip_address(sys.argv[1])
    if ip.version != 4 or ip.is_unspecified or ip.is_multicast or ip.is_loopback:
        raise ValueError()
except ValueError:
    raise SystemExit("BIND_ADDRESS doit être une IPv4 LAN utilisable ou vide.")
PY
  command -v ip >/dev/null 2>&1 || die "iproute2 est requis pour vérifier l'adresse fournie."
  ip -o -4 addr show | awk '{split($4,a,"/"); print a[1]}' | grep -Fxq "$BIND_ADDRESS" || die "$BIND_ADDRESS n'est pas attribuée à cette VM."
fi

if [[ -r "$DATA_DIR/.env" ]]; then
  IMMICH_DB_PASSWORD="$(sed -n "s/^DB_PASSWORD=//p" "$DATA_DIR/.env" | head -n1)"
  [[ -n "$IMMICH_UPLOAD_DIR" ]] || IMMICH_UPLOAD_DIR="$(sed -n 's/^IMMICH_UPLOAD_DIR="//; s/"$//' "$DATA_DIR/.env" | head -n1)"
  [[ -n "$IMMICH_DB_DIR" ]] || IMMICH_DB_DIR="$(sed -n 's/^IMMICH_DB_DIR="//; s/"$//' "$DATA_DIR/.env" | head -n1)"
  [[ -n "$IMMICH_EXTERNAL_LIBRARY_DIR" ]] || IMMICH_EXTERNAL_LIBRARY_DIR="$(sed -n 's/^IMMICH_EXTERNAL_LIBRARY_DIR="//; s/"$//' "$DATA_DIR/.env" | head -n1)"
fi
if [[ "$SERVICES" == *immich* ]]; then
  if [[ -z "$IMMICH_DB_PASSWORD" ]]; then command -v openssl >/dev/null 2>&1 || die "openssl est requis pour générer le secret PostgreSQL Immich."; IMMICH_DB_PASSWORD="$(openssl rand -hex 24)"; fi
fi
if [[ -n "$IMMICH_DB_PASSWORD" ]]; then
  [[ "$IMMICH_DB_PASSWORD" =~ ^[A-Za-z0-9]{32,}$ ]] || die "Le secret PostgreSQL Immich existant est invalide."
fi
env_content="$(printf 'JELLYFIN_MEDIA_DIR="%s"\nNAVIDROME_MUSIC_DIR="%s"\nAUDIOBOOKSHELF_LIBRARY_DIR="%s"\nKAVITA_LIBRARY_DIR="%s"\nIMMICH_EXTERNAL_LIBRARY_DIR="%s"\nDATA_DIR="%s"\nBIND_ADDRESS=%s\nPUID=%s\nPGID=%s\nTZ=%s\nJELLYFIN_IMAGE=jellyfin/jellyfin:12.4\nNAVIDROME_IMAGE=navidrome/navidrome:0.65.0\nAUDIOBOOKSHELF_IMAGE=ghcr.io/advplyr/audiobookshelf:2.39.0\nKAVITA_IMAGE=ghcr.io/kareadita/kavita:0.9.2\n' "$JELLYFIN_MEDIA_DIR" "$NAVIDROME_MUSIC_DIR" "$AUDIOBOOKSHELF_LIBRARY_DIR" "$KAVITA_LIBRARY_DIR" "$IMMICH_EXTERNAL_LIBRARY_DIR" "$DATA_DIR" "$BIND_ADDRESS" "$PUID" "$PGID" "$TZ")"
if [[ -n "$IMMICH_DB_PASSWORD" ]]; then
  env_content+="IMMICH_UPLOAD_DIR=\"$IMMICH_UPLOAD_DIR\"
IMMICH_DB_DIR=\"$IMMICH_DB_DIR\"
DB_PASSWORD=$IMMICH_DB_PASSWORD
DB_USERNAME=postgres
DB_DATABASE_NAME=immich
IMMICH_VERSION=v4
"
  env_mode=0600
else env_mode=0640; fi
config_content=""
for key in SERVICES PORTAINER_URL ENDPOINT_ID CA_CERT JELLYFIN_MEDIA_DIR NAVIDROME_MUSIC_DIR AUDIOBOOKSHELF_LIBRARY_DIR KAVITA_LIBRARY_DIR IMMICH_UPLOAD_DIR IMMICH_DB_DIR IMMICH_EXTERNAL_LIBRARY_DIR DATA_DIR BIND_ADDRESS PUID PGID TZ API_KEY_FILE; do
  value="${!key:-}"
  printf -v quoted '%q' "$value"
  config_content+="$key=$quoted"$'\n'
done

render_compose() {
  local service="$1" source_file="$2" library_paths="$3" mount_base="$4"
  python3 - "$source_file" "$service" "$library_paths" "$mount_base" <<'PY'
import json, sys
source_file, service, raw_paths, mount_base = sys.argv[1:]
with open(source_file, encoding="utf-8") as handle:
    content = handle.read()
start = "      # VM_PREPARATION_LIBRARY_MOUNTS_START"
end = "      # VM_PREPARATION_LIBRARY_MOUNTS_END"
if start not in content or end not in content or content.index(start) >= content.index(end):
    raise SystemExit(f"Marqueurs de montages absents ou invalides dans {source_file}")
paths = [path for path in raw_paths.split(";") if path]
mounts = []
for index, path in enumerate(paths, start=1):
    if service == "immich":
        target = f"{mount_base}/library-{index}"
    elif index == 1:
        target = mount_base
    else:
        target = f"{mount_base}/library-{index}"
    mounts.extend([
        "      - type: bind",
        f"        source: {json.dumps(path, ensure_ascii=False)}",
        f"        target: {target}",
        "        read_only: true",
    ])
replacement = start
if mounts:
    replacement += "\n" + "\n".join(mounts)
replacement += "\n" + end
content = content.replace(start + "\n" + end, replacement, 1)
print(content, end="")
PY
}
preflight_target() {
  local target="$1" content="$2"
  if [[ -e "$target" ]] && ! cmp -s <(printf '%s' "$content") "$target" && (( FORCE_CONFIG == 0 )); then
    die "$target existe et diffère. Utiliser --force-config après sauvegarde."
  fi
}
preflight_target "$DATA_DIR/.env" "$env_content"
preflight_target "$CONFIG_FILE" "$config_content"
for service in ${SERVICES//,/ }; do
  target_file="$DATA_DIR/stacks/$service/compose.yaml"
  source_file="$SCRIPT_DIR/stacks/$service/compose.yaml"
  [[ -r "$source_file" ]] || die "Compose source absent : $source_file"
  case "$service" in
    jellyfin) library_paths="$JELLYFIN_MEDIA_DIR"; mount_base="/media" ;;
    navidrome) library_paths="$NAVIDROME_MUSIC_DIR"; mount_base="/music" ;;
    audiobookshelf) library_paths="$AUDIOBOOKSHELF_LIBRARY_DIR"; mount_base="/library" ;;
    kavita) library_paths="$KAVITA_LIBRARY_DIR"; mount_base="/library" ;;
    immich) library_paths="$IMMICH_EXTERNAL_LIBRARY_DIR"; mount_base="/external" ;;
  esac
  compose_content="$(render_compose "$service" "$source_file" "$library_paths" "$mount_base")"
  if [[ -e "$target_file" ]] && ! cmp -s <(printf '%s' "$compose_content") "$target_file" && (( FORCE_CONFIG == 0 )); then
    die "$target_file diffère du Compose généré. Utiliser --force-config après vérification."
  fi
  case "$service" in
    jellyfin) dirs=("$DATA_DIR/jellyfin/config" "$DATA_DIR/jellyfin/cache") ;;
    navidrome) dirs=("$DATA_DIR/navidrome") ;;
    audiobookshelf) dirs=("$DATA_DIR/audiobookshelf/config" "$DATA_DIR/audiobookshelf/metadata") ;;
    kavita) dirs=("$DATA_DIR/kavita") ;;
    immich) dirs=("$DATA_DIR/immich/cache") ;;
  esac
  for dir in "${dirs[@]}"; do
    [[ ! -e "$dir" || -d "$dir" ]] || die "$dir existe mais n'est pas un dossier."
  done
done

write_file() {
  local target="$1" content="$2" mode="$3" force="$4" tmp backup
  if [[ -e "$target" ]] && cmp -s <(printf '%s' "$content") "$target"; then
    log "Configuration identique conservée : $target"
    return
  fi
  if [[ -e "$target" && "$force" != "1" ]]; then
    die "$target existe et diffère. Utiliser --force-config après sauvegarde."
  fi
  if [[ -e "$target" ]]; then
    backup="$target.$(date +%Y%m%d-%H%M%S)-$$.bak"
    cp -a "$target" "$backup"
    log "Sauvegarde créée : $backup"
  fi
  tmp="$(mktemp "$(dirname "$target")/.tmp.XXXXXX")"
  printf '%s' "$content" > "$tmp"
  chmod "$mode" "$tmp"
  mv -f "$tmp" "$target"
}

install -d -m 0700 "$PROFILE_STATE_DIR"
dirs_to_create=()
[[ -d "$DATA_DIR" ]] || dirs_to_create+=("$DATA_DIR")
[[ -d "$DATA_DIR/stacks" ]] || dirs_to_create+=("$DATA_DIR/stacks")
for service in ${SERVICES//,/ }; do
  [[ -d "$DATA_DIR/stacks/$service" ]] || dirs_to_create+=("$DATA_DIR/stacks/$service")
  case "$service" in
    jellyfin) dirs=("$DATA_DIR/jellyfin/config" "$DATA_DIR/jellyfin/cache") ;;
    navidrome) dirs=("$DATA_DIR/navidrome") ;;
    audiobookshelf) dirs=("$DATA_DIR/audiobookshelf/config" "$DATA_DIR/audiobookshelf/metadata") ;;
    kavita) dirs=("$DATA_DIR/kavita") ;;
    immich) dirs=("$DATA_DIR/immich/cache") ;;
  esac
  for dir in "${dirs[@]}"; do [[ -d "$dir" ]] || dirs_to_create+=("$dir"); done
done
if (("${#dirs_to_create[@]}" > 0)); then
  printf '[INFO] Répertoires qui seront créés :\n'
  printf '  - %s\n' "${dirs_to_create[@]}"
  if (( CONFIRM_CREATE_DATA_DIRS == 0 )); then
    if [[ -t 0 ]]; then
      read -r -p "Autoriser leur création sans modifier les dossiers existants ? [o/N] " answer
      [[ "${answer,,}" == "o" || "${answer,,}" == "oui" ]] || die "Création des répertoires annulée."
    else
      die "Des répertoires persistants manquent. Ajouter --confirm-create-data-dirs après vérification."
    fi
  fi
fi
if [[ ! -d "$DATA_DIR" ]]; then
  install -d -m 0750 -o "$PUID" -g "$PGID" "$DATA_DIR"
else
  check_directory_access "$PUID" "$PGID" read "$DATA_DIR" "racine DATA_DIR"
fi
[[ -d "$DATA_DIR/stacks" ]] || install -d -m 0750 "$DATA_DIR/stacks"
for service in ${SERVICES//,/ }; do
  [[ -d "$DATA_DIR/stacks/$service" ]] || install -d -m 0750 "$DATA_DIR/stacks/$service"
  case "$service" in
    jellyfin) dirs=("$DATA_DIR/jellyfin/config" "$DATA_DIR/jellyfin/cache") ;;
    navidrome) dirs=("$DATA_DIR/navidrome") ;;
    audiobookshelf) dirs=("$DATA_DIR/audiobookshelf/config" "$DATA_DIR/audiobookshelf/metadata") ;;
    kavita) dirs=("$DATA_DIR/kavita") ;;
    immich) dirs=("$DATA_DIR/immich/cache") ;;
  esac
  for dir in "${dirs[@]}"; do
    if [[ ! -d "$dir" ]]; then install -d -m 0750 -o "$PUID" -g "$PGID" "$dir"; fi
  done
done
for service in ${SERVICES//,/ }; do
  case "$service" in
    jellyfin) dirs=("$DATA_DIR/jellyfin/config" "$DATA_DIR/jellyfin/cache") ;;
    navidrome) dirs=("$DATA_DIR/navidrome") ;;
    audiobookshelf) dirs=("$DATA_DIR/audiobookshelf/config" "$DATA_DIR/audiobookshelf/metadata") ;;
    kavita) dirs=("$DATA_DIR/kavita") ;;
    immich) dirs=("$DATA_DIR/immich/cache") ;;
  esac
  for dir in "${dirs[@]}"; do check_directory_access "$PUID" "$PGID" write "$dir" "$service données persistantes"; done
done

write_file "$DATA_DIR/.env" "$env_content" "$env_mode" "$FORCE_CONFIG"
if [[ -n "$IMMICH_DB_PASSWORD" ]]; then chmod 0600 "$DATA_DIR/.env"; fi
for service in ${SERVICES//,/ }; do
  source_file="$SCRIPT_DIR/stacks/$service/compose.yaml"
  target_file="$DATA_DIR/stacks/$service/compose.yaml"
  case "$service" in
    jellyfin) library_paths="$JELLYFIN_MEDIA_DIR"; mount_base="/media" ;;
    navidrome) library_paths="$NAVIDROME_MUSIC_DIR"; mount_base="/music" ;;
    audiobookshelf) library_paths="$AUDIOBOOKSHELF_LIBRARY_DIR"; mount_base="/library" ;;
    kavita) library_paths="$KAVITA_LIBRARY_DIR"; mount_base="/library" ;;
    immich) library_paths="$IMMICH_EXTERNAL_LIBRARY_DIR"; mount_base="/external" ;;
  esac
  compose_content="$(render_compose "$service" "$source_file" "$library_paths" "$mount_base")"
  write_file "$target_file" "$compose_content" 0640 "$FORCE_CONFIG"
done
write_file "$CONFIG_FILE" "$config_content" 0600 "$FORCE_CONFIG"
chmod 0750 "$PROFILE_STATE_DIR"
log "Préparation locale terminée. Aucun conteneur n'a été créé ou supprimé."
