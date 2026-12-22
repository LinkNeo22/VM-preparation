#!/usr/bin/env bash
set -Eeuo pipefail

VERSION="1.3.0"
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
MEDIA_DIR="/srv/media"
DATA_DIR="/opt/homelab/divertissement"
BIND_ADDRESS=""
SERVICES="jellyfin"
FORCE=0

usage() {
  cat <<'EOF'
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
[[ -n "$BIND_ADDRESS" ]] || die "BIND_ADDRESS est obligatoire : fournir --bind avec l'IPv4 LAN de la VM."
command -v python3 >/dev/null 2>&1 || die "python3 est requis."
command -v ip >/dev/null 2>&1 || die "La commande ip est requise."

python3 - "$BIND_ADDRESS" <<'PY'
import ipaddress, sys
try:
    address = ipaddress.ip_address(sys.argv[1])
    if address.version != 4 or address.is_unspecified or address.is_multicast or address.is_loopback:
        raise ValueError()
except ValueError:
    raise SystemExit("Adresse IPv4 invalide : fournir une IPv4 LAN utilisable.")
PY
if ! ip -o -4 addr show | awk '{split($4,a,"/"); print a[1]}' | grep -Fxq "$BIND_ADDRESS"; then
  die "L'adresse $BIND_ADDRESS n'est pas attribuée à cette VM. Vérifier l'IP ou l'interface réseau."
fi

PUID="${SUDO_UID:-$(id -u nobody)}"
PGID="${SUDO_GID:-$(id -g nobody)}"
[[ "$PUID" =~ ^[0-9]+$ && "$PGID" =~ ^[0-9]+$ ]] || die "PUID/PGID invalides."
getent passwd "$PUID" >/dev/null || die "Aucun utilisateur local ne correspond à PUID=$PUID."
getent group "$PGID" >/dev/null || die "Aucun groupe local ne correspond à PGID=$PGID."

selected=()
for service in ${SERVICES//,/ }; do
  [[ -f "$SCRIPT_DIR/stacks/$service/compose.yaml" ]] || die "Définition de stack absente : $service"
  selected+=("$service")
done

# Pré-vérifier toutes les destinations avant toute modification pour éviter une préparation partielle.
for service in "${selected[@]}"; do
  target="$DATA_DIR/stacks/$service/compose.yaml"
  source="$SCRIPT_DIR/stacks/$service/compose.yaml"
  if [[ -e "$target" ]]; then
    if cmp -s "$source" "$target"; then
      log "Stack $service : définition déjà identique, aucune réécriture nécessaire."
    elif (( FORCE == 0 )); then
      die "$target existe et diffère. Relancer avec --force pour sauvegarder puis remplacer."
    fi
  fi
done

install -d -m 0755 "$MEDIA_DIR/Films" "$MEDIA_DIR/Series" "$MEDIA_DIR/Musique" "$MEDIA_DIR/Livres-audio" "$MEDIA_DIR/Podcasts" "$MEDIA_DIR/Mangas" "$MEDIA_DIR/BD" "$MEDIA_DIR/Livres-numeriques"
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
  log "Vérifier ses valeurs et recopier les variables nécessaires dans Portainer."
fi

for service in "${selected[@]}"; do
  stack_dir="$DATA_DIR/stacks/$service"
  install -d -m 0750 "$stack_dir"
  source="$SCRIPT_DIR/stacks/$service/compose.yaml"
  target="$stack_dir/compose.yaml"

  if [[ -e "$target" ]] && cmp -s "$source" "$target"; then
    log "Stack $service : fichier déjà à jour, conservé."
  else
    if [[ -e "$target" ]]; then
      backup="$target.$(date +%Y%m%d-%H%M%S).$$.bak"
      cp -a "$target" "$backup"
      log "Ancienne définition sauvegardée : $backup"
    fi
    temp="$(mktemp "$stack_dir/.compose.yaml.XXXXXX")"
    install -m 0640 "$source" "$temp"
    mv -f "$temp" "$target"
    log "Définition $service installée."
  fi

  case "$service" in
    jellyfin) install -d -m 0750 -o "$PUID" -g "$PGID" "$DATA_DIR/jellyfin/config" "$DATA_DIR/jellyfin/cache" ;;
    navidrome) install -d -m 0750 -o "$PUID" -g "$PGID" "$DATA_DIR/navidrome" ;;
    audiobookshelf) install -d -m 0750 -o "$PUID" -g "$PGID" "$DATA_DIR/audiobookshelf/config" "$DATA_DIR/audiobookshelf/metadata" ;;
    kavita) install -d -m 0750 -o "$PUID" -g "$PGID" "$DATA_DIR/kavita" ;;
  esac
done

chmod 0750 "$DATA_DIR" "$DATA_DIR/stacks"
chmod 0640 "$DATA_DIR/.env"
log "Préparation terminée. Aucun conteneur ni fichier de données n'a été supprimé."
log "Les stacks identiques sont laissées intactes ; les définitions différentes exigent --force."
