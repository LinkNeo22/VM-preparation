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
ROMM_ROMS_DIR=""
ROMM_ASSETS_DIR=""
ROMM_DB_PASSWORD=""
ROMM_DB_ROOT_PASSWORD=""
ROMM_AUTH_SECRET_KEY=""
IMMICH_DB_PASSWORD=""
IMMICH_PREVIOUS_VERSION=""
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
  echo "Usage: sudo bash configure.sh --data-dir PATH [--portainer-url HTTPS_URL --endpoint-id ID] [--confirm-create-data-dirs] [options]"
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
    --romm-roms-dir) (($# >= 2)) || die "Valeur manquante"; ROMM_ROMS_DIR="$2"; shift 2 ;;
    --romm-assets-dir) (($# >= 2)) || die "Valeur manquante"; ROMM_ASSETS_DIR="$2"; shift 2 ;;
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

# Restaurer les paramètres persistants avant toute validation. Les valeurs
# explicitement fournies à cette exécution restent prioritaires.
if [[ -n "$DATA_DIR" && -r "$DATA_DIR/.env" ]]; then
  IMMICH_DB_PASSWORD="$(sed -n 's/^DB_PASSWORD=//p' "$DATA_DIR/.env" | head -n1)"
  ROMM_DB_PASSWORD="$(sed -n 's/^ROMM_DB_PASSWORD=//p' "$DATA_DIR/.env" | head -n1)"
  ROMM_DB_ROOT_PASSWORD="$(sed -n 's/^ROMM_DB_ROOT_PASSWORD=//p' "$DATA_DIR/.env" | head -n1)"
  ROMM_AUTH_SECRET_KEY="$(sed -n 's/^ROMM_AUTH_SECRET_KEY=//p' "$DATA_DIR/.env" | head -n1)"
  [[ -n "$ROMM_ROMS_DIR" ]] || ROMM_ROMS_DIR="$(sed -n 's/^ROMM_ROMS_DIR="//; s/"$//' "$DATA_DIR/.env" | head -n1)"
  [[ -n "$ROMM_ASSETS_DIR" ]] || ROMM_ASSETS_DIR="$(sed -n 's/^ROMM_ASSETS_DIR="//; s/"$//' "$DATA_DIR/.env" | head -n1)"
  IMMICH_PREVIOUS_VERSION="$(sed -n 's/^IMMICH_VERSION=//p' "$DATA_DIR/.env" | head -n1)"
  [[ -n "$IMMICH_UPLOAD_DIR" ]] || IMMICH_UPLOAD_DIR="$(sed -n 's/^IMMICH_UPLOAD_DIR="//; s/"$//' "$DATA_DIR/.env" | head -n1)"
  [[ -n "$IMMICH_DB_DIR" ]] || IMMICH_DB_DIR="$(sed -n 's/^IMMICH_DB_DIR="//; s/"$//' "$DATA_DIR/.env" | head -n1)"
  [[ -n "$IMMICH_EXTERNAL_LIBRARY_DIR" ]] || IMMICH_EXTERNAL_LIBRARY_DIR="$(sed -n 's/^IMMICH_EXTERNAL_LIBRARY_DIR="//; s/"$//' "$DATA_DIR/.env" | head -n1)"
fi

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
[[ -d "$(dirname "$DATA_DIR")" ]] || die "Le dossier parent de DATA_DIR doit déjà exister ; le profil ne crée pas les ancêtres."
for key in JELLYFIN_MEDIA_DIR NAVIDROME_MUSIC_DIR AUDIOBOOKSHELF_LIBRARY_DIR KAVITA_LIBRARY_DIR IMMICH_UPLOAD_DIR IMMICH_DB_DIR IMMICH_EXTERNAL_LIBRARY_DIR ROMM_ROMS_DIR ROMM_ASSETS_DIR; do
  value="${!key}"
  [[ -z "$value" ]] && continue
  IFS=';' read -r -a path_list <<< "$value"
  for library_path in "${path_list[@]}"; do
    validate_simple_path "$library_path" "$key"
  done
done
if [[ -n "$PORTAINER_URL" ]]; then
  [[ "$PORTAINER_URL" =~ ^https://[^[:space:]]+$ ]] || die "PORTAINER_URL doit utiliser HTTPS."
  PORTAINER_URL="${PORTAINER_URL%/}"
fi
[[ -z "$ENDPOINT_ID" || "$ENDPOINT_ID" =~ ^[0-9]+$ ]] || die "ENDPOINT_ID doit être numérique."
[[ "$SERVICES" =~ ^(jellyfin|navidrome|audiobookshelf|kavita|immich|romm)(,(jellyfin|navidrome|audiobookshelf|kavita|immich|romm))*$ ]] || die "Liste de services invalide."
IFS=',' read -r -a selected_services <<< "$SERVICES"
declare -A unique_services=()
for service in "${selected_services[@]}"; do
  [[ -z "${unique_services[$service]:-}" ]] || die "Service sélectionné plusieurs fois : $service"
  unique_services[$service]=1
done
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
    romm) value="$ROMM_ROMS_DIR;$ROMM_ASSETS_DIR" ;;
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
        python3 - "$IMMICH_UPLOAD_DIR" "$IMMICH_DB_DIR" "$DATA_DIR" "$library_path" <<'PY'
import os, sys
upload, database, data, external = map(os.path.realpath, sys.argv[1:])
for root in (upload, database, data):
    if os.path.commonpath((root, external)) in (root, external):
        raise SystemExit(f"La bibliothèque externe {external} doit être distincte des stockages Immich {root}.")
PY
        check_directory_access "$PUID" "$PGID" read "$library_path" "bibliothèque externe Immich"
      done
    fi
    [[ -n "$db_value" && -d "$db_value" ]] || die "Le dossier de base PostgreSQL Immich doit exister : $db_value"
    if [[ -f "$db_value/PG_VERSION" ]]; then
      pg_version="$(<"$db_value/PG_VERSION")"
      [[ "$pg_version" == "19" && "$IMMICH_PREVIOUS_VERSION" =~ ^v4([.]|$) ]] || die "Base Immich existante détectée (PostgreSQL $pg_version, Immich ${IMMICH_PREVIOUS_VERSION:-version inconnue}). Ne pas la démarrer avec la nouvelle image automatiquement : sauvegarder et suivre le guide officiel de migration Immich v4, puis relancer après migration vers PostgreSQL 19 et VectorChord >= 0.4."
    elif find "$db_value" -mindepth 1 -maxdepth 1 ! -name lost+found -print -quit | grep -q .; then
      die "Le dossier PostgreSQL Immich contient déjà des données sans PG_VERSION. Migration/initialisation à vérifier manuellement ; aucun écrasement n'est autorisé."
    fi
    check_directory_access 999 999 write "$db_value" "base PostgreSQL Immich (UID:GID 999:999)"
    command -v findmnt >/dev/null 2>&1 || die "findmnt est requis pour vérifier le stockage PostgreSQL."
    db_fs="$(findmnt -n -o FSTYPE -T "$db_value" 2>/dev/null || true)"
    [[ "$db_fs" =~ ^(ext4|xfs|btrfs|zfs|f2fs|bcachefs)$ ]] || die "La base Immich doit utiliser un système de fichiers local pris en charge (ext4, xfs, btrfs, zfs, f2fs ou bcachefs ; détecté : ${db_fs:-inconnu})."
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

if [[ "$SERVICES" == *romm* ]]; then
  [[ -n "$ROMM_ROMS_DIR" && -d "$ROMM_ROMS_DIR" ]] || die "ROMM_ROMS_DIR doit être un dossier existant."
  [[ -n "$ROMM_ASSETS_DIR" && -d "$ROMM_ASSETS_DIR" ]] || die "ROMM_ASSETS_DIR doit être un dossier existant."
  check_directory_access "$PUID" "$PGID" read "$ROMM_ROMS_DIR" "ROMs RomM"
  check_directory_access "$PUID" "$PGID" write "$ROMM_ASSETS_DIR" "assets RomM"
  for secret in ROMM_DB_PASSWORD ROMM_DB_ROOT_PASSWORD ROMM_AUTH_SECRET_KEY; do
    [[ -n "${!secret}" ]] || { command -v openssl >/dev/null 2>&1 || die "openssl est requis pour les secrets RomM."; printf -v "$secret" '%s' "$(openssl rand -hex 32)"; }
    [[ "${!secret}" =~ ^[A-Fa-f0-9]{64}$ ]] || die "Secret RomM invalide : $secret"
  done
fi

if [[ "$SERVICES" == *immich* ]]; then
  if [[ -z "$IMMICH_DB_PASSWORD" ]]; then command -v openssl >/dev/null 2>&1 || die "openssl est requis pour générer le secret PostgreSQL Immich."; IMMICH_DB_PASSWORD="$(openssl rand -hex 24)"; fi
fi
if [[ -n "$IMMICH_DB_PASSWORD" ]]; then
  [[ "$IMMICH_DB_PASSWORD" =~ ^[A-Za-z0-9]{32,}$ ]] || die "Le secret PostgreSQL Immich existant est invalide."
fi
env_content="$(printf 'JELLYFIN_MEDIA_DIR="%s"\nNAVIDROME_MUSIC_DIR="%s"\nAUDIOBOOKSHELF_LIBRARY_DIR="%s"\nKAVITA_LIBRARY_DIR="%s"\nIMMICH_UPLOAD_DIR="%s"\nIMMICH_DB_DIR="%s"\nIMMICH_EXTERNAL_LIBRARY_DIR="%s"\nROMM_ROMS_DIR="%s"\nROMM_ASSETS_DIR="%s"\nROMM_DB_PASSWORD=%s\nROMM_DB_ROOT_PASSWORD=%s\nROMM_AUTH_SECRET_KEY=%s\nDB_PASSWORD=%s\nDB_USERNAME=postgres\nDB_DATABASE_NAME=immich\nIMMICH_VERSION=v4.0.1\nDATA_DIR="%s"\nBIND_ADDRESS=%s\nPUID=%s\nPGID=%s\nTZ=%s\nJELLYFIN_IMAGE=jellyfin/jellyfin:12.4\nNAVIDROME_IMAGE=navidrome/navidrome:0.65.0\nAUDIOBOOKSHELF_IMAGE=ghcr.io/advplyr/audiobookshelf:2.39.0\nKAVITA_IMAGE=ghcr.io/kareadita/kavita:0.9.2\n' "$JELLYFIN_MEDIA_DIR" "$NAVIDROME_MUSIC_DIR" "$AUDIOBOOKSHELF_LIBRARY_DIR" "$KAVITA_LIBRARY_DIR" "$IMMICH_UPLOAD_DIR" "$IMMICH_DB_DIR" "$IMMICH_EXTERNAL_LIBRARY_DIR" "$ROMM_ROMS_DIR" "$ROMM_ASSETS_DIR" "$ROMM_DB_PASSWORD" "$ROMM_DB_ROOT_PASSWORD" "$ROMM_AUTH_SECRET_KEY" "$IMMICH_DB_PASSWORD" "$DATA_DIR" "$BIND_ADDRESS" "$PUID" "$PGID" "$TZ")"
env_mode=0640
if [[ -n "$IMMICH_DB_PASSWORD" || -n "$ROMM_DB_PASSWORD" ]]; then env_mode=0600; fi
config_content=""
for key in SERVICES PORTAINER_URL ENDPOINT_ID CA_CERT JELLYFIN_MEDIA_DIR NAVIDROME_MUSIC_DIR AUDIOBOOKSHELF_LIBRARY_DIR KAVITA_LIBRARY_DIR IMMICH_UPLOAD_DIR IMMICH_DB_DIR IMMICH_EXTERNAL_LIBRARY_DIR ROMM_ROMS_DIR ROMM_ASSETS_DIR DATA_DIR BIND_ADDRESS PUID PGID TZ API_KEY_FILE; do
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
    romm) library_paths="$ROMM_ROMS_DIR"; mount_base="/romm/library" ;;
    romm) library_paths="$ROMM_ROMS_DIR"; mount_base="/romm/library" ;;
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
    romm) dirs=("$DATA_DIR/romm/resources" "$DATA_DIR/romm/redis-data" "$DATA_DIR/romm/config") ;;
    romm) dirs=("$DATA_DIR/romm/resources" "$DATA_DIR/romm/redis-data" "$DATA_DIR/romm/config" "$DATA_DIR/romm/mariadb") ;;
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
    romm) dirs=("$DATA_DIR/romm/resources" "$DATA_DIR/romm/redis-data" "$DATA_DIR/romm/config") ;;
  esac
  for dir in "${dirs[@]}"; do [[ -d "$dir" ]] || dirs_to_create+=("$dir"); done
  [[ "$service" != romm || -d "$DATA_DIR/romm/mariadb" ]] || dirs_to_create+=("$DATA_DIR/romm/mariadb")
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
[[ -d "$DATA_DIR/stacks" ]] || install -d -m 0750 -g "$PGID" "$DATA_DIR/stacks"
for service in ${SERVICES//,/ }; do
  [[ -d "$DATA_DIR/stacks/$service" ]] || install -d -m 0750 -g "$PGID" "$DATA_DIR/stacks/$service"
  check_directory_access "$PUID" "$PGID" read "$DATA_DIR/stacks/$service" "fichiers Compose $service"
  case "$service" in
    jellyfin) dirs=("$DATA_DIR/jellyfin/config" "$DATA_DIR/jellyfin/cache") ;;
    navidrome) dirs=("$DATA_DIR/navidrome") ;;
    audiobookshelf) dirs=("$DATA_DIR/audiobookshelf/config" "$DATA_DIR/audiobookshelf/metadata") ;;
    kavita) dirs=("$DATA_DIR/kavita") ;;
    immich) dirs=("$DATA_DIR/immich/cache") ;;
    romm) dirs=("$DATA_DIR/romm/resources" "$DATA_DIR/romm/redis-data" "$DATA_DIR/romm/config") ;;
  esac
  for dir in "${dirs[@]}"; do
    if [[ ! -d "$dir" ]]; then install -d -m 0750 -o "$PUID" -g "$PGID" "$dir"; fi
  done
done
if [[ "$SERVICES" == *romm* ]]; then
  db_dir="$DATA_DIR/romm/mariadb"
  if [[ ! -d "$db_dir" ]]; then install -d -m 0750 -o 999 -g 999 "$db_dir"; else check_directory_access 999 999 write "$db_dir" "base MariaDB RomM (UID:GID 999:999)"; fi
fi
for service in ${SERVICES//,/ }; do
  case "$service" in
    jellyfin) dirs=("$DATA_DIR/jellyfin/config" "$DATA_DIR/jellyfin/cache") ;;
    navidrome) dirs=("$DATA_DIR/navidrome") ;;
    audiobookshelf) dirs=("$DATA_DIR/audiobookshelf/config" "$DATA_DIR/audiobookshelf/metadata") ;;
    kavita) dirs=("$DATA_DIR/kavita") ;;
    immich) dirs=("$DATA_DIR/immich/cache") ;;
    romm) dirs=("$DATA_DIR/romm/resources" "$DATA_DIR/romm/redis-data" "$DATA_DIR/romm/config") ;;
  esac
  for dir in "${dirs[@]}"; do check_directory_access "$PUID" "$PGID" write "$dir" "$service données persistantes"; done
done

write_file "$DATA_DIR/.env" "$env_content" "$env_mode" "$FORCE_CONFIG"
if [[ -n "$IMMICH_DB_PASSWORD" || -n "$ROMM_DB_PASSWORD" ]]; then chmod 0600 "$DATA_DIR/.env"; fi
for service in ${SERVICES//,/ }; do
  source_file="$SCRIPT_DIR/stacks/$service/compose.yaml"
  target_file="$DATA_DIR/stacks/$service/compose.yaml"
  case "$service" in
    jellyfin) library_paths="$JELLYFIN_MEDIA_DIR"; mount_base="/media" ;;
    navidrome) library_paths="$NAVIDROME_MUSIC_DIR"; mount_base="/music" ;;
    audiobookshelf) library_paths="$AUDIOBOOKSHELF_LIBRARY_DIR"; mount_base="/library" ;;
    kavita) library_paths="$KAVITA_LIBRARY_DIR"; mount_base="/library" ;;
    immich) library_paths="$IMMICH_EXTERNAL_LIBRARY_DIR"; mount_base="/external" ;;
    romm) library_paths="$ROMM_ROMS_DIR"; mount_base="/romm/library" ;;
  esac
  compose_content="$(render_compose "$service" "$source_file" "$library_paths" "$mount_base")"
  write_file "$target_file" "$compose_content" 0640 "$FORCE_CONFIG"
  chgrp "$PGID" "$target_file"
  chmod 0640 "$target_file"
  if command -v docker >/dev/null 2>&1 && docker compose version >/dev/null 2>&1; then
    docker compose --env-file "$DATA_DIR/.env" -f "$target_file" config --quiet ||
      die "Le Compose de $service est invalide. Aucun déploiement Portainer ne doit être lancé."
  else
    die "Docker Compose V2 est requis pour valider le Compose de $service."
  fi
done
write_file "$CONFIG_FILE" "$config_content" 0600 "$FORCE_CONFIG"
chmod 0750 "$PROFILE_STATE_DIR"
log "Préparation locale terminée. Aucun conteneur n'a été créé ou supprimé."
