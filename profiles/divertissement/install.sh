#!/usr/bin/env bash
set -Eeuo pipefail

VERSION="1.3.0"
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
Profil Divertissement — préparation de stacks Portainer indépendantes.

Usage:
  sudo bash install.sh [options]

Options:
  --services LIST    jellyfin,navidrome,audiobookshelf,kavita
  --media-dir PATH   Répertoire des médias (défaut : /srv/media)
  --data-dir PATH    Répertoire des données (défaut : /opt/homelab/divertissement)
  --bind IPv4        IPv4 LAN réellement attribuée à la VM (sinon détection)
  --force            Remplacer les compose.yaml différents après sauvegarde
  --dry-run          Afficher les actions sans modifier le système
  --check            Vérifier les conteneurs préparés et démarrés
  --list-services    Afficher les services disponibles
  --version          Afficher la version du profil
  --help             Afficher cette aide

Chaque service sélectionné est préparé comme une stack Portainer distincte.
Le déploiement des conteneurs s'effectue ensuite dans Portainer.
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
[[ -f "$SCRIPT_DIR/configure.sh" && -f "$SCRIPT_DIR/check.sh" ]] || die "Fichiers du profil incomplets."

if (( CHECK )); then
  exec bash "$SCRIPT_DIR/check.sh" --data-dir "$DATA_DIR" --services "$SERVICES"
fi
[[ "$EUID" -eq 0 ]] || die "Exécuter avec sudo."

if [[ -z "$BIND_ADDRESS" ]]; then
  command -v ip >/dev/null 2>&1 || die "Commande ip absente : fournir --bind avec l'IPv4 LAN."
  BIND_ADDRESS="$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for (i=1;i<=NF;i++) if ($i=="src") {print $(i+1); exit}}')"
fi
[[ -n "$BIND_ADDRESS" ]] || die "Détection IPv4 impossible : fournir --bind."

if (( DRY_RUN )); then
  log "DRY-RUN : services=$SERVICES"
  log "Médias=$MEDIA_DIR ; données=$DATA_DIR ; adresse LAN=$BIND_ADDRESS"
  for service in ${SERVICES//,/ }; do log " - $DATA_DIR/stacks/$service/compose.yaml"; done
  log "Aucune modification effectuée ; Docker et le daemon ne sont pas requis pour ce mode."
  exit 0
fi

command -v docker >/dev/null 2>&1 || die "Docker Engine est requis."
docker info >/dev/null 2>&1 || die "Le daemon Docker n'est pas actif ou inaccessible."
command -v python3 >/dev/null 2>&1 || die "python3 est requis."
command -v ip >/dev/null 2>&1 || die "La commande ip est requise."

args=(--media-dir "$MEDIA_DIR" --data-dir "$DATA_DIR" --bind "$BIND_ADDRESS" --services "$SERVICES")
(( FORCE )) && args+=(--force)
install -d -m 0750 /var/log
touch "$LOG"
chmod 0600 "$LOG"
exec > >(tee -a "$LOG") 2>&1
bash "$SCRIPT_DIR/configure.sh" "${args[@]}"
log "Préparation terminée. Aucun conteneur n'a été déployé automatiquement."
log "Créer une stack Portainer distincte pour chaque fichier compose.yaml sous $DATA_DIR/stacks."
log "Recopier les variables d'environnement nécessaires depuis $DATA_DIR/.env dans chaque stack."
log "Consulter $SCRIPT_DIR/README.md pour la procédure détaillée."
