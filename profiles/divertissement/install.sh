#!/usr/bin/env bash
set -Eeuo pipefail
VERSION="2.4.0"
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
DATA_DIR=""
BIND_ADDRESS=""
PORTAINER_URL=""
ENDPOINT_ID=""
API_KEY_SOURCE=""
CA_CERT=""
SERVICES="jellyfin"
PUID="${SUDO_UID:-1000}"
PGID="${SUDO_GID:-1000}"
TZ="Europe/Paris"
DRY_RUN=0
CHECK=0
FORCE_CONFIG=0
FORCE_UPDATE=0
NON_INTERACTIVE=0
ALLOW_ALL_INTERFACES=0
CONFIRM_CREATE_DATA_DIRS=0
CONFIRM_STANDARDS=0
usage() {
  cat <<'EOF'
Profil Divertissement v2.4.0 — déploiement automatique via l'API Portainer.
Usage: sudo bash install.sh [options]
  --services LIST       jellyfin,navidrome,audiobookshelf,kavita,immich (jellyfin par défaut)
  --jellyfin-media-dir PATH         Dossier médias de Jellyfin
  --navidrome-music-dir PATH        Dossier musical de Navidrome
  --audiobookshelf-library-dir PATH Dossier bibliothèques d’Audiobookshelf
  --kavita-library-dir PATH         Dossier bibliothèques de Kavita
  --immich-upload-dir PATH           Stockage photos/vidéos importées par Immich
  --immich-db-dir PATH               Stockage local de la base PostgreSQL Immich (SSD)
  --immich-external-library-dir PATH Dossier photo externe à lire (optionnel, répétable)
Les options de bibliothèques --*-dir peuvent être répétées pour monter plusieurs dossiers.
  --data-dir PATH       Racine des configurations et données persistantes (obligatoire, à choisir)
  --bind IPv4           IPv4 LAN de cette VM (recommandé)
  --allow-all-interfaces Confirmer explicitement une publication sur toutes les interfaces
  --confirm-create-data-dirs Autoriser la création des répertoires persistants manquants
  --confirm-standards    Autoriser l'exécution automatique du socle Standards en mode non interactif
  --portainer-url URL   URL HTTPS de Portainer Server
  --endpoint-id ID      Identifiant de l'environnement Docker Portainer
  --api-key-file FILE   Fichier contenant le jeton API Portainer
  --ca-cert FILE        Certificat CA pour une PKI privée
  --puid UID --pgid GID Identité des dossiers persistants
  --tz ZONE             Fuseau horaire
  --force-config        Remplacer les fichiers locaux après sauvegarde
  --force-update        Remplacer explicitement une stack Portainer divergente
  --dry-run             Simuler sans connexion API ni modification
  --check               Vérifier les stacks déjà déployées
  --non-interactive     Interdire les questions interactives
  --version --help      Informations et aide
Le profil standards doit être exécuté. Une application = une stack Portainer.
EOF
}
die() { echo "[ERREUR] $*" >&2; exit 1; }
log() { echo "[INFO] $*"; }
prompt_library_paths() {
  local variable="$1" first_prompt="$2" next_prompt="$3" value="${!1:-}" path=""
  if [[ -z "$value" ]]; then
    read -r -p "$first_prompt" path
    [[ -n "$path" ]] || die "Au moins un dossier est requis pour ce service."
    printf -v "$variable" '%s' "$path"
  fi
  while :; do
    read -r -p "$next_prompt" path
    [[ -n "$path" ]] || break
    value="${!variable}"
    if [[ -n "$value" ]]; then value+=";$path"; else value="$path"; fi
    printf -v "$variable" '%s' "$value"
  done
}
if [[ -r "$CONFIG_FILE" ]]; then
  # shellcheck disable=SC1090
  source "$CONFIG_FILE"
fi
while (($#)); do
  case "$1" in
    --services) (($# >= 2)) || die "Valeur manquante"; SERVICES="$2"; shift 2 ;;
    --jellyfin-media-dir) (($# >= 2)) || die "Valeur manquante"; if [[ -n "${JELLYFIN_MEDIA_DIR}" ]]; then JELLYFIN_MEDIA_DIR+=";$2"; else JELLYFIN_MEDIA_DIR="$2"; fi; shift 2 ;;
    --navidrome-music-dir) (($# >= 2)) || die "Valeur manquante"; if [[ -n "${NAVIDROME_MUSIC_DIR}" ]]; then NAVIDROME_MUSIC_DIR+=";$2"; else NAVIDROME_MUSIC_DIR="$2"; fi; shift 2 ;;
    --audiobookshelf-library-dir) (($# >= 2)) || die "Valeur manquante"; if [[ -n "${AUDIOBOOKSHELF_LIBRARY_DIR}" ]]; then AUDIOBOOKSHELF_LIBRARY_DIR+=";$2"; else AUDIOBOOKSHELF_LIBRARY_DIR="$2"; fi; shift 2 ;;
    --kavita-library-dir) (($# >= 2)) || die "Valeur manquante"; if [[ -n "${KAVITA_LIBRARY_DIR}" ]]; then KAVITA_LIBRARY_DIR+=";$2"; else KAVITA_LIBRARY_DIR="$2"; fi; shift 2 ;;
    --immich-upload-dir) (($# >= 2)) || die "Valeur manquante"; IMMICH_UPLOAD_DIR="$2"; shift 2 ;;
    --immich-db-dir) (($# >= 2)) || die "Valeur manquante"; IMMICH_DB_DIR="$2"; shift 2 ;;
    --immich-external-library-dir) (($# >= 2)) || die "Valeur manquante"; if [[ -n "$IMMICH_EXTERNAL_LIBRARY_DIR" ]]; then IMMICH_EXTERNAL_LIBRARY_DIR+=";$2"; else IMMICH_EXTERNAL_LIBRARY_DIR="$2"; fi; shift 2 ;;
    --data-dir) (($# >= 2)) || die "Valeur manquante"; DATA_DIR="$2"; shift 2 ;;
    --bind) (($# >= 2)) || die "Valeur manquante"; BIND_ADDRESS="$2"; shift 2 ;;
    --portainer-url) (($# >= 2)) || die "Valeur manquante"; PORTAINER_URL="$2"; shift 2 ;;
    --endpoint-id) (($# >= 2)) || die "Valeur manquante"; ENDPOINT_ID="$2"; shift 2 ;;
    --api-key-file) (($# >= 2)) || die "Valeur manquante"; API_KEY_SOURCE="$2"; shift 2 ;;
    --ca-cert) (($# >= 2)) || die "Valeur manquante"; CA_CERT="$2"; shift 2 ;;
    --puid) (($# >= 2)) || die "Valeur manquante"; PUID="$2"; shift 2 ;;
    --pgid) (($# >= 2)) || die "Valeur manquante"; PGID="$2"; shift 2 ;;
    --tz) (($# >= 2)) || die "Valeur manquante"; TZ="$2"; shift 2 ;;
    --force-config) FORCE_CONFIG=1; shift ;;
    --force-update) FORCE_UPDATE=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    --check) CHECK=1; shift ;;
    --non-interactive) NON_INTERACTIVE=1; shift ;;
    --allow-all-interfaces) ALLOW_ALL_INTERFACES=1; shift ;;
    --confirm-create-data-dirs) CONFIRM_CREATE_DATA_DIRS=1; shift ;;
    --confirm-standards) CONFIRM_STANDARDS=1; shift ;;
    --version) echo "$VERSION"; exit 0 ;;
    -h|--help) usage; exit 0 ;;
    *) die "Option inconnue : $1" ;;
  esac
done
[[ "$SERVICES" =~ ^(jellyfin|navidrome|audiobookshelf|kavita|immich)(,(jellyfin|navidrome|audiobookshelf|kavita|immich))*$ ]] || die "Liste de services invalide."
if (( CHECK )); then exec bash "$SCRIPT_DIR/check.sh" --services "$SERVICES"; fi
if [[ -z "$DATA_DIR" && "$DRY_RUN" == "0" ]]; then
  if (( NON_INTERACTIVE == 0 )) && [[ -t 0 ]]; then
    read -r -p "Chemin absolu pour les configurations, caches et données persistantes des services : " DATA_DIR
  else
    die "DATA_DIR doit être choisi. Fournir --data-dir en mode non interactif."
  fi
fi
if [[ -n "$DATA_DIR" ]]; then
  python3 - "$DATA_DIR" <<'PY'
import sys
path = sys.argv[1]
allowed = set("/_.- ")
if not path.startswith("/") or any(not (char.isalnum() or char in allowed) for char in path):
    raise SystemExit("DATA_DIR doit être un chemin absolu composé de lettres, chiffres, espaces, /, _, . et -.")
PY
fi
if [[ -z "$BIND_ADDRESS" && "$NON_INTERACTIVE" == "0" && -t 0 ]]; then
  read -r -p "IPv4 LAN attribuée à cette VM pour publier les services (recommandé) : " BIND_ADDRESS
fi
if [[ -z "$BIND_ADDRESS" && "$DRY_RUN" == "0" && "$ALLOW_ALL_INTERFACES" == "0" ]]; then
  if (( NON_INTERACTIVE == 0 )) && [[ -t 0 ]]; then
    echo "ATTENTION : sans IPv4 de liaison, Docker publiera les ports sur toutes les interfaces de la VM."
    read -r -p "Confirmer explicitement cette exposition (le pare-feu doit limiter l'accès au LAN) ? [o/N] " answer
    [[ "${answer,,}" == "o" || "${answer,,}" == "oui" ]] || die "Fournir --bind avec une IPv4 LAN ou confirmer avec --allow-all-interfaces."
    ALLOW_ALL_INTERFACES=1
  else
    die "En mode non interactif, fournir --bind ou confirmer --allow-all-interfaces."
  fi
fi
if [[ -n "$BIND_ADDRESS" ]]; then
  command -v ip >/dev/null 2>&1 || die "iproute2 est requis pour vérifier l’adresse fournie."
  python3 - "$BIND_ADDRESS" <<'PY'
import ipaddress, sys
try:
    address = ipaddress.ip_address(sys.argv[1])
    if address.version != 4 or address.is_unspecified or address.is_multicast or address.is_loopback:
        raise ValueError()
except ValueError:
    raise SystemExit("Adresse invalide : fournir une IPv4 LAN attribuée à cette VM, ou laisser vide.")
PY
  ip -o -4 addr show | awk '{split($4,a,"/"); print a[1]}' | grep -Fxq "$BIND_ADDRESS" || die "L'adresse fournie n'est pas attribuée à cette VM."
fi
for service in ${SERVICES//,/ }; do
  if (( NON_INTERACTIVE == 0 )) && [[ -t 0 ]]; then
    case "$service" in
      jellyfin) prompt_library_paths JELLYFIN_MEDIA_DIR "Premier dossier multimédia pour Jellyfin : " "Autre dossier pour Jellyfin (vide pour terminer) : " ;;
      navidrome) prompt_library_paths NAVIDROME_MUSIC_DIR "Premier dossier musical pour Navidrome : " "Autre dossier musical (vide pour terminer) : " ;;
      audiobookshelf) prompt_library_paths AUDIOBOOKSHELF_LIBRARY_DIR "Premier dossier livres audio/podcasts : " "Autre dossier Audiobookshelf (vide pour terminer) : " ;;
      kavita) prompt_library_paths KAVITA_LIBRARY_DIR "Premier dossier mangas/BD/livres numériques : " "Autre dossier Kavita (vide pour terminer) : " ;;
      immich)
        [[ -n "$IMMICH_UPLOAD_DIR" ]] || read -r -p "Dossier de stockage des photos et vidéos importées par Immich (écriture requise) : " IMMICH_UPLOAD_DIR
        [[ -n "$IMMICH_DB_DIR" ]] || read -r -p "Dossier local SSD existant pour la base PostgreSQL Immich (pas de NFS/SMB) : " IMMICH_DB_DIR
        while :; do
          read -r -p "Dossier photo externe à lire dans Immich (facultatif, vide pour terminer) : " path
          [[ -n "$path" ]] || break
          if [[ "$SERVICES" == *immich* && -n "$IMMICH_EXTERNAL_LIBRARY_DIR" ]]; then IMMICH_EXTERNAL_LIBRARY_DIR+=";$path"; else IMMICH_EXTERNAL_LIBRARY_DIR="$path"; fi
        done ;;
    esac
  fi
done
if (( DRY_RUN == 0 )); then
  for service in ${SERVICES//,/ }; do
    case "$service" in
      jellyfin) path="$JELLYFIN_MEDIA_DIR" ;;
      navidrome) path="$NAVIDROME_MUSIC_DIR" ;;
      audiobookshelf) path="$AUDIOBOOKSHELF_LIBRARY_DIR" ;;
      kavita) path="$KAVITA_LIBRARY_DIR" ;;
      immich) path="$IMMICH_UPLOAD_DIR"; db_path="$IMMICH_DB_DIR" ;;
    esac
    IFS=';' read -r -a service_paths <<< "$path"
    for library_path in "${service_paths[@]}"; do
      [[ "$library_path" = /* && -d "$library_path" ]] || die "Chaque chemin de stockage de $service doit être un dossier absolu existant : $library_path"
    done
    if [[ "$service" == "immich" ]]; then
      [[ "$db_path" = /* ]] || die "IMMICH_DB_DIR doit être un chemin absolu."
      [[ -d "$db_path" ]] || die "Le dossier IMMICH_DB_DIR doit exister sur un stockage local."
      command -v findmnt >/dev/null 2>&1 || die "findmnt est requis pour vérifier le stockage PostgreSQL."
      db_fs="$(findmnt -n -o FSTYPE -T "$db_path" 2>/dev/null || true)"
      [[ -n "$db_fs" && ! "$db_fs" =~ ^(nfs|nfs4|cifs|smb3|sshfs|ceph|fuse[.]sshfs)$ ]] || die "La base Immich doit utiliser un système de fichiers local, pas un partage réseau (détecté : ${db_fs:-inconnu})."
    fi
  done
  if [[ "$SERVICES" == *immich* && -n "$IMMICH_EXTERNAL_LIBRARY_DIR" ]]; then
    IFS=';' read -r -a external_paths <<< "$IMMICH_EXTERNAL_LIBRARY_DIR"
    for library_path in "${external_paths[@]}"; do
      [[ "$library_path" = /* && -d "$library_path" ]] || die "Chaque bibliothèque externe Immich doit être un dossier absolu existant : $library_path"
    done
  fi
fi
if [[ ! "$PORTAINER_URL" =~ ^https://[^[:space:]]+$ ]]; then
  if (( NON_INTERACTIVE == 0 )) && [[ -t 0 ]]; then read -r -p "URL HTTPS de Portainer Server : " PORTAINER_URL
  else die "Fournir --portainer-url avec l'URL HTTPS de Portainer Server."; fi
fi
if [[ ! "$ENDPOINT_ID" =~ ^[0-9]+$ ]]; then
  if (( NON_INTERACTIVE == 0 )) && [[ -t 0 ]]; then read -r -p "ID de l'environnement Docker Portainer : " ENDPOINT_ID
  else die "Fournir --endpoint-id."; fi
fi
[[ "$ENDPOINT_ID" =~ ^[0-9]+$ ]] || die "Endpoint ID invalide."
PORTAINER_URL="${PORTAINER_URL%/}"
if (( DRY_RUN )); then
  log "DRY-RUN : services=$SERVICES"
  log "VM=$(hostname), liaison réseau=${BIND_ADDRESS:-toutes les interfaces}, endpoint=$ENDPOINT_ID, Portainer=$PORTAINER_URL"
  log "Stockages : Jellyfin=$JELLYFIN_MEDIA_DIR ; Navidrome=$NAVIDROME_MUSIC_DIR ; Audiobookshelf=$AUDIOBOOKSHELF_LIBRARY_DIR ; Kavita=$KAVITA_LIBRARY_DIR ; Immich uploads=$IMMICH_UPLOAD_DIR ; Immich DB=$IMMICH_DB_DIR"
  log "Données persistantes=$DATA_DIR"
  for service in ${SERVICES//,/ }; do log "Stack à déployer : divertissement-$service"; done
  log "Aucune connexion API et aucune modification effectuées."
  exit 0
fi
[[ "$EUID" -eq 0 ]] || die "Exécuter avec sudo."
LOG_FILE="/var/log/profile-divertissement.log"
mkdir -p /var/log
touch "$LOG_FILE"
chmod 0600 "$LOG_FILE"
exec > >(tee -a "$LOG_FILE") 2>&1
if command -v flock >/dev/null 2>&1; then
  exec 9>/run/lock/profile-divertissement.lock
  flock -n 9 || die "Une autre installation du profil Divertissement est déjà en cours."
fi
STANDARDS_SCRIPT="$SCRIPT_DIR/../standards/prepare-vm-debian.sh"
STANDARDS_MARKER="/etc/prepare-vm-debian/standards-completed"
[[ -r "$STANDARDS_SCRIPT" ]] || die "Script standards absent : $STANDARDS_SCRIPT"
if [[ ! -f "$STANDARDS_MARKER" ]]; then
  if (( NON_INTERACTIVE )); then
    (( CONFIRM_STANDARDS )) || die "Le socle standards sera exécuté automatiquement, mais nécessite l'accord explicite en mode non interactif : ajouter --confirm-standards."
  else
    read -r -p "Le socle Standards doit être exécuté avant ce profil. Il mettra Debian à jour, installera les outils communs et Docker si nécessaire. Continuer ? [o/N] " answer
    [[ "${answer,,}" == "o" || "${answer,,}" == "oui" ]] || die "Exécution annulée avant toute modification."
  fi
  log "Exécution automatique du socle standards avant le profil spécialisé."
  bash "$STANDARDS_SCRIPT" --profile-bootstrap
  [[ -f "$STANDARDS_MARKER" ]] || die "Le socle standards n'a pas confirmé sa réussite. Aucun service multimédia n'a été déployé."
fi
[[ -f /etc/os-release ]] || die "Système Debian non détecté."
# shellcheck disable=SC1091
source /etc/os-release
[[ "${ID:-}" == "debian" && ( "${VERSION_ID:-}" == "12" || "${VERSION_ID:-}" == "13" ) ]] || die "Debian 12 ou 13 est requis."
command -v docker >/dev/null 2>&1 || die "Docker absent : exécuter le profil standards et installer Docker."
docker info >/dev/null 2>&1 || die "Le daemon Docker est arrêté ou inaccessible."
for command_name in curl ss python3 sha256sum install; do command -v "$command_name" >/dev/null 2>&1 || die "Commande requise absente : $command_name"; done
[[ "$(dpkg --print-architecture)" == "amd64" || "$(dpkg --print-architecture)" == "arm64" ]] || die "Architecture prise en charge pour les cinq applications : amd64 ou arm64."
if ! command -v jq >/dev/null 2>&1; then
  command -v apt-get >/dev/null 2>&1 || die "jq absent et apt-get indisponible."
  log "Installation du prérequis jq depuis les dépôts Debian."
  apt-get update
  DEBIAN_FRONTEND=noninteractive apt-get install -y jq
fi
command -v jq >/dev/null 2>&1 || die "Installation de jq impossible."
[[ -z "$CA_CERT" || -r "$CA_CERT" ]] || die "Certificat CA absent ou illisible."
if [[ -z "$API_KEY_SOURCE" ]]; then API_KEY_SOURCE="$API_KEY_FILE"; fi
install -d -m 0700 "$PROFILE_STATE_DIR"
if [[ -n "${PORTAINER_API_KEY:-}" ]]; then
  [[ "$PORTAINER_API_KEY" =~ ^[A-Za-z0-9._~-]+$ ]] || die "Format de PORTAINER_API_KEY invalide."
  printf '%s' "$PORTAINER_API_KEY" > "$API_KEY_FILE"
  unset PORTAINER_API_KEY
  chmod 0600 "$API_KEY_FILE"
elif [[ -n "$API_KEY_SOURCE" && -r "$API_KEY_SOURCE" ]]; then
  if [[ "$API_KEY_SOURCE" != "$API_KEY_FILE" ]]; then install -m 0600 "$API_KEY_SOURCE" "$API_KEY_FILE"; fi
elif (( NON_INTERACTIVE == 0 )) && [[ -t 0 ]]; then
  read -r -s -p "Jeton API Portainer (saisie masquée) : " api_key
  echo
  [[ "$api_key" =~ ^[A-Za-z0-9._~-]+$ ]] || die "Jeton API vide ou format invalide."
  printf '%s' "$api_key" > "$API_KEY_FILE"
  unset api_key
  chmod 0600 "$API_KEY_FILE"
else
  die "Jeton API absent. Fournir --api-key-file ou PORTAINER_API_KEY."
fi
chmod 0600 "$API_KEY_FILE"
source "$SCRIPT_DIR/lib/portainer-api.sh"
portainer_api_init
endpoint="$(portainer_api GET "/endpoints/$ENDPOINT_ID")"
[[ "$(jq -r '.Status // 0' <<< "$endpoint")" == "1" ]] || die "L'environnement Portainer $ENDPOINT_ID n'est pas en ligne."
endpoint_type="$(jq -r '.Type // 0' <<< "$endpoint")"
[[ "$endpoint_type" == "1" || "$endpoint_type" == "2" || "$endpoint_type" == "4" ]] || die "L'endpoint choisi n'est pas un environnement Docker."
docker_info="$(portainer_api GET "/endpoints/$ENDPOINT_ID/docker/info")"
remote_host="$(jq -r '.Name // empty' <<< "$docker_info")"
[[ -n "$remote_host" && "${remote_host,,}" == "$(hostname | tr '[:upper:]' '[:lower:]')" ]] || die "L'endpoint $ENDPOINT_ID ne correspond pas à cette VM. Hôte Portainer : ${remote_host:-inconnu} ; VM locale : $(hostname)."
[[ "$(jq -r '.Swarm.LocalNodeState // "inactive"' <<< "$docker_info")" != "active" ]] || die "Le profil prend en charge Docker standalone, pas Swarm."
for service in ${SERVICES//,/ }; do
  case "$service" in jellyfin) port=8096 ;; navidrome) port=4533 ;; audiobookshelf) port=13378 ;; kavita) port=5000 ;; immich) port=2283 ;; esac
  if ss -H -ltn "sport = :$port" | grep -q .; then
    expected_container="divertissement-$service"
    [[ "$service" == "immich" ]] && expected_container="divertissement-immich-server"
    if ! docker ps --format '{{.Names}}' | grep -Fxq "$expected_container"; then
      die "Le port TCP $port est déjà utilisé par un autre service. Résoudre le conflit avant le déploiement."
    fi
  fi
done
mem_kb="$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo)"
if [[ "$mem_kb" =~ ^[0-9]+$ ]] && (( mem_kb < 2097152 )); then log "AVERTISSEMENT : moins de 2 Gio de mémoire disponible ; vérifier les ressources de la VM."; fi
if [[ "$SERVICES" == *immich* && "$mem_kb" =~ ^[0-9]+$ ]] && (( mem_kb < 6291456 )); then log "AVERTISSEMENT : Immich recommande au moins 6 Gio de RAM (8 Gio conseillés)."; fi
if [[ "$SERVICES" == *immich* ]]; then
  cpu_count="$(nproc)"
  if (( cpu_count < 2 )); then
    log "AVERTISSEMENT : Immich recommande au moins 2 cœurs CPU ; 4 cœurs sont conseillés."
  elif (( cpu_count < 4 )); then
    log "AVERTISSEMENT : Immich fonctionnera avec $cpu_count cœurs, mais 4 cœurs sont conseillés."
  fi
fi
if [[ -d "$(dirname "$DATA_DIR")" ]]; then free_mb="$(df -Pm "$(dirname "$DATA_DIR")" | awk 'NR==2 {print $4}')"; else free_mb="$(df -Pm / | awk 'NR==2 {print $4}')"; fi
if [[ "$free_mb" =~ ^[0-9]+$ ]] && (( free_mb < 10240 )); then log "AVERTISSEMENT : moins de 10 Gio libres sur le stockage des données."; fi
args=(--portainer-url "$PORTAINER_URL" --endpoint-id "$ENDPOINT_ID" --bind "$BIND_ADDRESS"
      --jellyfin-media-dir "$JELLYFIN_MEDIA_DIR" --navidrome-music-dir "$NAVIDROME_MUSIC_DIR"
      --audiobookshelf-library-dir "$AUDIOBOOKSHELF_LIBRARY_DIR" --kavita-library-dir "$KAVITA_LIBRARY_DIR"
      --immich-upload-dir "$IMMICH_UPLOAD_DIR" --immich-db-dir "$IMMICH_DB_DIR" --immich-external-library-dir "$IMMICH_EXTERNAL_LIBRARY_DIR"
      --data-dir "$DATA_DIR" --services "$SERVICES"
      --puid "$PUID" --pgid "$PGID" --tz "$TZ")
[[ -n "$CA_CERT" ]] && args+=(--ca-cert "$CA_CERT")
(( FORCE_CONFIG )) && args+=(--force-config)
(( CONFIRM_CREATE_DATA_DIRS )) && args+=(--confirm-create-data-dirs)
bash "$SCRIPT_DIR/configure.sh" "${args[@]}"
deploy_args=(deploy --services "$SERVICES")
(( FORCE_UPDATE )) && deploy_args+=(--force-update)
bash "$SCRIPT_DIR/portainer.sh" "${deploy_args[@]}"
log "Déploiement demandé à Portainer. Vérification des conteneurs et accès HTTP..."
bash "$SCRIPT_DIR/portainer.sh" check --services "$SERVICES" --wait 180
log "Profil Divertissement installé et vérifié."

  [[ "$DATA_DIR" = /* && "$DATA_DIR" =~ $data_path_regex ]] || die "DATA_DIR doit être un chemin absolu avec des caractères simples."
fi
if [[ -z "$BIND_ADDRESS" && "$NON_INTERACTIVE" == "0" && -t 0 ]]; then
  read -r -p "IPv4 LAN attribuée à cette VM pour publier les services (recommandé) : " BIND_ADDRESS
fi
if [[ -z "$BIND_ADDRESS" && "$DRY_RUN" == "0" && "$ALLOW_ALL_INTERFACES" == "0" ]]; then
  if (( NON_INTERACTIVE == 0 )) && [[ -t 0 ]]; then
    echo "ATTENTION : sans IPv4 de liaison, Docker publiera les ports sur toutes les interfaces de la VM."
    read -r -p "Confirmer explicitement cette exposition (le pare-feu doit limiter l'accès au LAN) ? [o/N] " answer
    [[ "${answer,,}" == "o" || "${answer,,}" == "oui" ]] || die "Fournir --bind avec une IPv4 LAN ou confirmer avec --allow-all-interfaces."
    ALLOW_ALL_INTERFACES=1
  else
    die "En mode non interactif, fournir --bind ou confirmer --allow-all-interfaces."
  fi
fi
if [[ -n "$BIND_ADDRESS" ]]; then
  command -v ip >/dev/null 2>&1 || die "iproute2 est requis pour vérifier l’adresse fournie."
  python3 - "$BIND_ADDRESS" <<'PY'
import ipaddress, sys
try:
    address = ipaddress.ip_address(sys.argv[1])
    if address.version != 4 or address.is_unspecified or address.is_multicast or address.is_loopback:
        raise ValueError()
except ValueError:
    raise SystemExit("Adresse invalide : fournir une IPv4 LAN attribuée à cette VM, ou laisser vide.")
PY
  ip -o -4 addr show | awk '{split($4,a,"/"); print a[1]}' | grep -Fxq "$BIND_ADDRESS" || die "L'adresse fournie n'est pas attribuée à cette VM."
fi
for service in ${SERVICES//,/ }; do
  if (( NON_INTERACTIVE == 0 )) && [[ -t 0 ]]; then
    case "$service" in
      jellyfin) prompt_library_paths JELLYFIN_MEDIA_DIR "Premier dossier multimédia pour Jellyfin : " "Autre dossier pour Jellyfin (vide pour terminer) : " ;;
      navidrome) prompt_library_paths NAVIDROME_MUSIC_DIR "Premier dossier musical pour Navidrome : " "Autre dossier musical (vide pour terminer) : " ;;
      audiobookshelf) prompt_library_paths AUDIOBOOKSHELF_LIBRARY_DIR "Premier dossier livres audio/podcasts : " "Autre dossier Audiobookshelf (vide pour terminer) : " ;;
      kavita) prompt_library_paths KAVITA_LIBRARY_DIR "Premier dossier mangas/BD/livres numériques : " "Autre dossier Kavita (vide pour terminer) : " ;;
      immich)
        [[ -n "$IMMICH_UPLOAD_DIR" ]] || read -r -p "Dossier de stockage des photos et vidéos importées par Immich (écriture requise) : " IMMICH_UPLOAD_DIR
        [[ -n "$IMMICH_DB_DIR" ]] || read -r -p "Dossier local SSD existant pour la base PostgreSQL Immich (pas de NFS/SMB) : " IMMICH_DB_DIR
        while :; do
          read -r -p "Dossier photo externe à lire dans Immich (facultatif, vide pour terminer) : " path
          [[ -n "$path" ]] || break
          if [[ "$SERVICES" == *immich* && -n "$IMMICH_EXTERNAL_LIBRARY_DIR" ]]; then IMMICH_EXTERNAL_LIBRARY_DIR+=";$path"; else IMMICH_EXTERNAL_LIBRARY_DIR="$path"; fi
        done ;;
    esac
  fi
done
if (( DRY_RUN == 0 )); then
  for service in ${SERVICES//,/ }; do
    case "$service" in
      jellyfin) path="$JELLYFIN_MEDIA_DIR" ;;
      navidrome) path="$NAVIDROME_MUSIC_DIR" ;;
      audiobookshelf) path="$AUDIOBOOKSHELF_LIBRARY_DIR" ;;
      kavita) path="$KAVITA_LIBRARY_DIR" ;;
      immich) path="$IMMICH_UPLOAD_DIR"; db_path="$IMMICH_DB_DIR" ;;
    esac
    IFS=';' read -r -a service_paths <<< "$path"
    for library_path in "${service_paths[@]}"; do
      [[ "$library_path" = /* && -d "$library_path" ]] || die "Chaque chemin de stockage de $service doit être un dossier absolu existant : $library_path"
    done
    if [[ "$service" == "immich" ]]; then
      [[ "$db_path" = /* ]] || die "IMMICH_DB_DIR doit être un chemin absolu."
      [[ -d "$db_path" ]] || die "Le dossier IMMICH_DB_DIR doit exister sur un stockage local."
      command -v findmnt >/dev/null 2>&1 || die "findmnt est requis pour vérifier le stockage PostgreSQL."
      db_fs="$(findmnt -n -o FSTYPE -T "$db_path" 2>/dev/null || true)"
      [[ -n "$db_fs" && ! "$db_fs" =~ ^(nfs|nfs4|cifs|smb3|sshfs|ceph|fuse[.]sshfs)$ ]] || die "La base Immich doit utiliser un système de fichiers local, pas un partage réseau (détecté : ${db_fs:-inconnu})."
    fi
  done
  if [[ "$SERVICES" == *immich* && -n "$IMMICH_EXTERNAL_LIBRARY_DIR" ]]; then
    IFS=';' read -r -a external_paths <<< "$IMMICH_EXTERNAL_LIBRARY_DIR"
    for library_path in "${external_paths[@]}"; do
      [[ "$library_path" = /* && -d "$library_path" ]] || die "Chaque bibliothèque externe Immich doit être un dossier absolu existant : $library_path"
    done
  fi
fi
if [[ ! "$PORTAINER_URL" =~ ^https://[^[:space:]]+$ ]]; then
  if (( NON_INTERACTIVE == 0 )) && [[ -t 0 ]]; then read -r -p "URL HTTPS de Portainer Server : " PORTAINER_URL
  else die "Fournir --portainer-url avec l'URL HTTPS de Portainer Server."; fi
fi
if [[ ! "$ENDPOINT_ID" =~ ^[0-9]+$ ]]; then
  if (( NON_INTERACTIVE == 0 )) && [[ -t 0 ]]; then read -r -p "ID de l'environnement Docker Portainer : " ENDPOINT_ID
  else die "Fournir --endpoint-id."; fi
fi
[[ "$ENDPOINT_ID" =~ ^[0-9]+$ ]] || die "Endpoint ID invalide."
PORTAINER_URL="${PORTAINER_URL%/}"
if (( DRY_RUN )); then
  log "DRY-RUN : services=$SERVICES"
  log "VM=$(hostname), liaison réseau=${BIND_ADDRESS:-toutes les interfaces}, endpoint=$ENDPOINT_ID, Portainer=$PORTAINER_URL"
  log "Stockages : Jellyfin=$JELLYFIN_MEDIA_DIR ; Navidrome=$NAVIDROME_MUSIC_DIR ; Audiobookshelf=$AUDIOBOOKSHELF_LIBRARY_DIR ; Kavita=$KAVITA_LIBRARY_DIR ; Immich uploads=$IMMICH_UPLOAD_DIR ; Immich DB=$IMMICH_DB_DIR"
  log "Données persistantes=$DATA_DIR"
  for service in ${SERVICES//,/ }; do log "Stack à déployer : divertissement-$service"; done
  log "Aucune connexion API et aucune modification effectuées."
  exit 0
fi
[[ "$EUID" -eq 0 ]] || die "Exécuter avec sudo."
LOG_FILE="/var/log/profile-divertissement.log"
mkdir -p /var/log
touch "$LOG_FILE"
chmod 0600 "$LOG_FILE"
exec > >(tee -a "$LOG_FILE") 2>&1
if command -v flock >/dev/null 2>&1; then
  exec 9>/run/lock/profile-divertissement.lock
  flock -n 9 || die "Une autre installation du profil Divertissement est déjà en cours."
fi
STANDARDS_SCRIPT="$SCRIPT_DIR/../standards/prepare-vm-debian.sh"
STANDARDS_MARKER="/etc/prepare-vm-debian/standards-completed"
[[ -r "$STANDARDS_SCRIPT" ]] || die "Script standards absent : $STANDARDS_SCRIPT"
if [[ ! -f "$STANDARDS_MARKER" ]]; then
  if (( NON_INTERACTIVE )); then
    (( CONFIRM_STANDARDS )) || die "Le socle standards sera exécuté automatiquement, mais nécessite l'accord explicite en mode non interactif : ajouter --confirm-standards."
  else
    read -r -p "Le socle Standards doit être exécuté avant ce profil. Il mettra Debian à jour, installera les outils communs et Docker si nécessaire. Continuer ? [o/N] " answer
    [[ "${answer,,}" == "o" || "${answer,,}" == "oui" ]] || die "Exécution annulée avant toute modification."
  fi
  log "Exécution automatique du socle standards avant le profil spécialisé."
  bash "$STANDARDS_SCRIPT" --profile-bootstrap
  [[ -f "$STANDARDS_MARKER" ]] || die "Le socle standards n'a pas confirmé sa réussite. Aucun service multimédia n'a été déployé."
fi
[[ -f /etc/os-release ]] || die "Système Debian non détecté."
# shellcheck disable=SC1091
source /etc/os-release
[[ "${ID:-}" == "debian" && ( "${VERSION_ID:-}" == "12" || "${VERSION_ID:-}" == "13" ) ]] || die "Debian 12 ou 13 est requis."
command -v docker >/dev/null 2>&1 || die "Docker absent : exécuter le profil standards et installer Docker."
docker info >/dev/null 2>&1 || die "Le daemon Docker est arrêté ou inaccessible."
for command_name in curl ss python3 sha256sum install; do command -v "$command_name" >/dev/null 2>&1 || die "Commande requise absente : $command_name"; done
[[ "$(dpkg --print-architecture)" == "amd64" || "$(dpkg --print-architecture)" == "arm64" ]] || die "Architecture prise en charge pour les cinq applications : amd64 ou arm64."
if ! command -v jq >/dev/null 2>&1; then
  command -v apt-get >/dev/null 2>&1 || die "jq absent et apt-get indisponible."
  log "Installation du prérequis jq depuis les dépôts Debian."
  apt-get update
  DEBIAN_FRONTEND=noninteractive apt-get install -y jq
fi
command -v jq >/dev/null 2>&1 || die "Installation de jq impossible."
[[ -z "$CA_CERT" || -r "$CA_CERT" ]] || die "Certificat CA absent ou illisible."
if [[ -z "$API_KEY_SOURCE" ]]; then API_KEY_SOURCE="$API_KEY_FILE"; fi
install -d -m 0700 "$PROFILE_STATE_DIR"
if [[ -n "${PORTAINER_API_KEY:-}" ]]; then
  [[ "$PORTAINER_API_KEY" =~ ^[A-Za-z0-9._~-]+$ ]] || die "Format de PORTAINER_API_KEY invalide."
  printf '%s' "$PORTAINER_API_KEY" > "$API_KEY_FILE"
  unset PORTAINER_API_KEY
  chmod 0600 "$API_KEY_FILE"
elif [[ -n "$API_KEY_SOURCE" && -r "$API_KEY_SOURCE" ]]; then
  if [[ "$API_KEY_SOURCE" != "$API_KEY_FILE" ]]; then install -m 0600 "$API_KEY_SOURCE" "$API_KEY_FILE"; fi
elif (( NON_INTERACTIVE == 0 )) && [[ -t 0 ]]; then
  read -r -s -p "Jeton API Portainer (saisie masquée) : " api_key
  echo
  [[ "$api_key" =~ ^[A-Za-z0-9._~-]+$ ]] || die "Jeton API vide ou format invalide."
  printf '%s' "$api_key" > "$API_KEY_FILE"
  unset api_key
  chmod 0600 "$API_KEY_FILE"
else
  die "Jeton API absent. Fournir --api-key-file ou PORTAINER_API_KEY."
fi
chmod 0600 "$API_KEY_FILE"
source "$SCRIPT_DIR/lib/portainer-api.sh"
portainer_api_init
endpoint="$(portainer_api GET "/endpoints/$ENDPOINT_ID")"
[[ "$(jq -r '.Status // 0' <<< "$endpoint")" == "1" ]] || die "L'environnement Portainer $ENDPOINT_ID n'est pas en ligne."
endpoint_type="$(jq -r '.Type // 0' <<< "$endpoint")"
[[ "$endpoint_type" == "1" || "$endpoint_type" == "2" || "$endpoint_type" == "4" ]] || die "L'endpoint choisi n'est pas un environnement Docker."
docker_info="$(portainer_api GET "/endpoints/$ENDPOINT_ID/docker/info")"
remote_host="$(jq -r '.Name // empty' <<< "$docker_info")"
[[ -n "$remote_host" && "${remote_host,,}" == "$(hostname | tr '[:upper:]' '[:lower:]')" ]] || die "L'endpoint $ENDPOINT_ID ne correspond pas à cette VM. Hôte Portainer : ${remote_host:-inconnu} ; VM locale : $(hostname)."
[[ "$(jq -r '.Swarm.LocalNodeState // "inactive"' <<< "$docker_info")" != "active" ]] || die "Le profil prend en charge Docker standalone, pas Swarm."
for service in ${SERVICES//,/ }; do
  case "$service" in jellyfin) port=8096 ;; navidrome) port=4533 ;; audiobookshelf) port=13378 ;; kavita) port=5000 ;; immich) port=2283 ;; esac
  if ss -H -ltn "sport = :$port" | grep -q .; then
    expected_container="divertissement-$service"
    [[ "$service" == "immich" ]] && expected_container="divertissement-immich-server"
    if ! docker ps --format '{{.Names}}' | grep -Fxq "$expected_container"; then
      die "Le port TCP $port est déjà utilisé par un autre service. Résoudre le conflit avant le déploiement."
    fi
  fi
done
mem_kb="$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo)"
if [[ "$mem_kb" =~ ^[0-9]+$ ]] && (( mem_kb < 2097152 )); then log "AVERTISSEMENT : moins de 2 Gio de mémoire disponible ; vérifier les ressources de la VM."; fi
if [[ "$SERVICES" == *immich* && "$mem_kb" =~ ^[0-9]+$ ]] && (( mem_kb < 6291456 )); then log "AVERTISSEMENT : Immich recommande au moins 6 Gio de RAM (8 Gio conseillés)."; fi
if [[ "$SERVICES" == *immich* ]]; then
  cpu_count="$(nproc)"
  if (( cpu_count < 2 )); then
    log "AVERTISSEMENT : Immich recommande au moins 2 cœurs CPU ; 4 cœurs sont conseillés."
  elif (( cpu_count < 4 )); then
    log "AVERTISSEMENT : Immich fonctionnera avec $cpu_count cœurs, mais 4 cœurs sont conseillés."
  fi
fi
if [[ -d "$(dirname "$DATA_DIR")" ]]; then free_mb="$(df -Pm "$(dirname "$DATA_DIR")" | awk 'NR==2 {print $4}')"; else free_mb="$(df -Pm / | awk 'NR==2 {print $4}')"; fi
if [[ "$free_mb" =~ ^[0-9]+$ ]] && (( free_mb < 10240 )); then log "AVERTISSEMENT : moins de 10 Gio libres sur le stockage des données."; fi
args=(--portainer-url "$PORTAINER_URL" --endpoint-id "$ENDPOINT_ID" --bind "$BIND_ADDRESS"
      --jellyfin-media-dir "$JELLYFIN_MEDIA_DIR" --navidrome-music-dir "$NAVIDROME_MUSIC_DIR"
      --audiobookshelf-library-dir "$AUDIOBOOKSHELF_LIBRARY_DIR" --kavita-library-dir "$KAVITA_LIBRARY_DIR"
      --immich-upload-dir "$IMMICH_UPLOAD_DIR" --immich-db-dir "$IMMICH_DB_DIR" --immich-external-library-dir "$IMMICH_EXTERNAL_LIBRARY_DIR"
      --data-dir "$DATA_DIR" --services "$SERVICES"
      --puid "$PUID" --pgid "$PGID" --tz "$TZ")
[[ -n "$CA_CERT" ]] && args+=(--ca-cert "$CA_CERT")
(( FORCE_CONFIG )) && args+=(--force-config)
(( CONFIRM_CREATE_DATA_DIRS )) && args+=(--confirm-create-data-dirs)
bash "$SCRIPT_DIR/configure.sh" "${args[@]}"
deploy_args=(deploy --services "$SERVICES")
(( FORCE_UPDATE )) && deploy_args+=(--force-update)
bash "$SCRIPT_DIR/portainer.sh" "${deploy_args[@]}"
log "Déploiement demandé à Portainer. Vérification des conteneurs et accès HTTP..."
bash "$SCRIPT_DIR/portainer.sh" check --services "$SERVICES" --wait 180
log "Profil Divertissement installé et vérifié."
