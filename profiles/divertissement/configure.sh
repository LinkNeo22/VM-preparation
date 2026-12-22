#!/usr/bin/env bash
set -Eeuo pipefail
VERSION="1.2.0"
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
MEDIA_DIR="/srv/media"
DATA_DIR="/opt/homelab/divertissement"
BIND_ADDRESS=""
SERVICES="jellyfin"
FORCE=0
usage() { cat <<'EOF'
Usage: sudo bash configure.sh [--media-dir PATH] [--data-dir PATH] [--bind IPv4] [--services LIST] [--force]
Prépare une stack Portainer indépendante par service sélectionné.
EOF
}
log() { printf '[%s] %s\n' "$(date '+%F %T')" "$*"; }
die() { log "ERREUR : $*"; exit 1; }
while (($#)); do
  case "$1" in
    --media-dir) (($# >= 2)) || die "Valeur manquante"; MEDIA_DIR="$2"; shift 2 ;;
    --data-dir) (($# >= 2)) || die "Valeur manquante"; DATA_DIR="$2"; shift 2 ;;
    --bind) (($# >= 2)) || die "Valeur manquante"; BIND_ADDRESS="$2"; shift 2 ;;
    --services) (($# >= 2)) || die "Valeur manquante"; SERVICES="$2"; shift 2 ;;
    --force) FORCE=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "Option inconnue : $1" ;;
  esac
done
[[ "$EUID" -eq 0 ]] || die "Exécuter avec sudo."
[[ "$MEDIA_DIR" = /* && "$DATA_DIR" = /* ]] || die "Les chemins doivent être absolus."
[[ "$SERVICES" =~ ^(jellyfin|navidrome|audiobookshelf|kavita)(,(jellyfin|navidrome|audiobookshelf|kavita))*$ ]] || die "Liste de services invalide."
if [[ -z "$BIND_ADDRESS" ]]; then
  command -v ip >/dev/null 2>&1 || die "Commande ip absente : fournir --bind."
  BIND_ADDRESS="$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for (i=1;i<=NF;i++) if ($i=="src") {print $(i+1); exit}}')"
fi
[[ -n "$BIND_ADDRESS" ]] || die "Impossible de détecter l'IPv4 LAN : fournir --bind."
command -v python3 >/dev/null 2>&1 || die "python3 est requis."
python3 - "$BIND_ADDRESS" <<'PY'
import ipaddress, sys
try:
    ip = ipaddress.ip_address(sys.argv[1])
    if ip.version != 4 or ip.is_unspecified or ip.is_multicast:
        raise ValueError()
except ValueError:
    raise SystemExit("Adresse IPv4 invalide ou non utilisable.")
PY
PUID="${SUDO_UID:-1000}"
PGID="${SUDO_GID:-1000}"
[[ "$PUID" =~ ^[0-9]+$ && "$PGID" =~ ^[0-9]+$ ]] || die "PUID/PGID invalides."
for service in ${SERVICES//,/ }; do
  [[ -f "$SCRIPT_DIR/stacks/$service/compose.yaml" ]] || die "Définition de stack absente : $service"
done
install -d -m 0755 "$MEDIA_DIR/Films" "$MEDIA_DIR/Series" "$MEDIA_DIR/Musique" "$MEDIA_DIR/Livres-audio" "$MEDIA_DIR/Mangas"
install -d -m 0750 "$DATA_DIR" "$DATA_DIR/stacks"
if [[ ! -e "$DATA_DIR/.env" ]]; then
  cat > "$DATA_DIR/.env" <<EOF
MEDIA_DIR=$MEDIA_DIR
DATA_DIR=$DATA_DIR
BIND_ADDRESS=$BIND_ADDRESS
PUID=$PUID
PGID=$PGID
TZ=Europe/Paris
JELLYFIN_IMAGE=jellyfin/jellyfin:10.10.7
NAVIDROME_IMAGE=deluan/navidrome:0.54.5
AUDIOBOOKSHELF_IMAGE=ghcr.io/advplyr/audiobookshelf:2.19.5
KAVITA_IMAGE=jvmilazz0/kavita:0.8.4
EOF
  chmod 0640 "$DATA_DIR/.env"
else
  log "Fichier .env existant conservé sans modification."
  log "Vérifier manuellement chemins, adresse LAN, PUID/PGID et tags d'images."
fi
for service in ${SERVICES//,/ }; do
  stack_dir="$DATA_DIR/stacks/$service"
  install -d -m 0750 "$stack_dir"
  if [[ -e "$stack_dir/compose.yaml" ]]; then
    (( FORCE == 1 )) || die "$stack_dir/compose.yaml existe. Vérifier le fichier ou relancer avec --force."
    cp -a "$stack_dir/compose.yaml" "$stack_dir/compose.yaml.$(date +%Y%m%d-%H%M%S).bak"
  fi
  install -m 0640 "$SCRIPT_DIR/stacks/$service/compose.yaml" "$stack_dir/compose.yaml"
  case "$service" in
    jellyfin) install -d -m 0750 -o "$PUID" -g "$PGID" "$DATA_DIR/jellyfin/config" "$DATA_DIR/jellyfin/cache" ;;
    navidrome) install -d -m 0750 -o "$PUID" -g "$PGID" "$DATA_DIR/navidrome" ;;
    audiobookshelf) install -d -m 0750 -o "$PUID" -g "$PGID" "$DATA_DIR/audiobookshelf/config" "$DATA_DIR/audiobookshelf/metadata" ;;
    kavita) install -d -m 0750 -o "$PUID" -g "$PGID" "$DATA_DIR/kavita" ;;
  esac
  log "Stack $service préparée dans $stack_dir"
done
chmod 0750 "$DATA_DIR" "$DATA_DIR/stacks"
chmod 0640 "$DATA_DIR/.env"
log "Fichiers préparés. Les stacks non sélectionnées et les données existantes ne sont pas modifiées."
log "Copier les variables de $DATA_DIR/.env dans l'environnement de chaque stack Portainer."
