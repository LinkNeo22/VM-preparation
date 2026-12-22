#!/usr/bin/env bash
set -Eeuo pipefail

VERSION="1.1.0"
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
MEDIA_DIR="/srv/media"
DATA_DIR="/opt/homelab/divertissement"
BIND_ADDRESS=""
SERVICES="jellyfin"
DRY_RUN=0
CHECK=0
FORCE=0
LOG="/var/log/profile-divertissement.log"

usage() {
  cat <<'EOF'
Profil Divertissement — préparation d'une stack Portainer.

Usage:
  sudo bash install.sh [options]

Options:
  --services LIST    jellyfin,navidrome,audiobookshelf,kavita
  --media-dir PATH   Répertoire des médias (défaut : /srv/media)
  --data-dir PATH    Répertoire des données (défaut : /opt/homelab/divertissement)
  --bind IPv4        Adresse IPv4 LAN (défaut : détection automatique)
  --force            Remplacer compose.yaml après sauvegarde
  --dry-run          Afficher les actions sans modifier le système
  --check            Exécuter check.sh
  --list-services    Afficher les services disponibles
  --version          Afficher la version du profil
  --help             Afficher cette aide

Le script prépare les fichiers. Le déploiement des conteneurs s'effectue
ensuite dans Portainer, conformément aux règles du projet.
EOF
}

log() { printf '[%s] %s\n' "$(date '+%F %T')" "$*"; }
die() { log "ERREUR : $*"; exit 1; }

while (($#)); do
  case "$1" in
    --services) (($# >= 2)) || die "Valeur manquante pour --services"; SERVICES="$2"; shift 2 ;;
    --media-dir) (($# >= 2)) || die "Valeur manquante pour --media-dir"; MEDIA_DIR="$2"; shift 2 ;;
    --data-dir) (($# >= 2)) || die "Valeur manquante pour --data-dir"; DATA_DIR="$2"; shift 2 ;;
    --bind) (($# >= 2)) || die "Valeur manquante pour --bind"; BIND_ADDRESS="$2"; shift 2 ;;
    --force) FORCE=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    --check) CHECK=1; shift ;;
    --list-services) echo "jellyfin navidrome audiobookshelf kavita"; exit 0 ;;
    --version) echo "$VERSION"; exit 0 ;;
    -h|--help) usage; exit 0 ;;
    *) die "Option inconnue : $1" ;;
  esac
done

[[ "$SERVICES" =~ ^(jellyfin|navidrome|audiobookshelf|kavita)(,(jellyfin|navidrome|audiobookshelf|kavita))*$ ]] || die "Liste de services invalide."
[[ "$MEDIA_DIR" = /* && "$DATA_DIR" = /* ]] || die "Les chemins doivent être absolus."
[[ -f "$SCRIPT_DIR/configure.sh" && -f "$SCRIPT_DIR/check.sh" && -f "$SCRIPT_DIR/compose.yaml" ]] || die "Fichiers du profil incomplets."

if (( CHECK )); then
  exec bash "$SCRIPT_DIR/check.sh" --data-dir "$DATA_DIR" --services "$SERVICES"
fi

[[ "$EUID" -eq 0 ]] || die "Exécuter avec sudo."
command -v docker >/dev/null 2>&1 || die "Docker Engine est requis. Utiliser le profil standard pour l'installer."
docker compose version >/dev/null 2>&1 || die "Le plugin Docker Compose V2 est requis."

if [[ -z "$BIND_ADDRESS" ]]; then
  command -v ip >/dev/null 2>&1 || die "La commande ip est absente : fournir --bind avec une IPv4 LAN."
  BIND_ADDRESS="$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for (i=1;i<=NF;i++) if ($i=="src") {print $(i+1); exit}}')"
fi
[[ -n "$BIND_ADDRESS" ]] || die "Détection de l'IPv4 LAN impossible : fournir --bind."

if (( DRY_RUN )); then
  log "DRY-RUN : services=$SERVICES"
  log "Médias=$MEDIA_DIR ; données=$DATA_DIR ; adresse LAN=$BIND_ADDRESS"
  log "Aucune modification effectuée."
  exit 0
fi

install -d -m 0750 /var/log
touch "$LOG"
chmod 0600 "$LOG"
exec > >(tee -a "$LOG") 2>&1

args=(--media-dir "$MEDIA_DIR" --data-dir "$DATA_DIR" --bind "$BIND_ADDRESS" --services "$SERVICES")
(( FORCE )) && args+=(--force)
bash "$SCRIPT_DIR/configure.sh" "${args[@]}"

if docker ps --format '{{.Names}}' | grep -Eiq '(^|[-_])(portainer|portainer_agent)([-_]|$)'; then
  log "Conteneur Portainer ou Agent Portainer détecté sur cet hôte."
else
  log "AVERTISSEMENT : aucun conteneur Portainer/Agent détecté localement."
  log "Un Portainer distant reste possible ; vérifier que l'endpoint cible ce Docker Engine."
fi

log "Préparation terminée. Aucun conteneur n'a été déployé automatiquement."
log "Dans Portainer : Stacks > Add stack > Web editor, charger le contenu de $DATA_DIR/compose.yaml."
log "Renseigner les variables décrites dans $DATA_DIR/.env et déployer la stack."
log "Consulter $SCRIPT_DIR/README.md pour la procédure détaillée."
