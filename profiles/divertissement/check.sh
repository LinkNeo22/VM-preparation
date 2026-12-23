#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PROFILE_STATE_DIR="/etc/vm-preparation/profiles/divertissement"
CONFIG_FILE="$PROFILE_STATE_DIR/config.env"
SERVICES=""
WAIT_SECONDS=60
usage() { echo "Usage: sudo bash check.sh [--services LIST] [--wait SECONDS]"; }
die() { echo "[ERREUR] $*" >&2; exit 1; }

while (($#)); do
  case "$1" in
    --services) (($# >= 2)) || die "Valeur manquante"; SERVICES="$2"; shift 2 ;;
    --wait) (($# >= 2)) || die "Valeur manquante"; WAIT_SECONDS="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) die "Option inconnue : $1" ;;
  esac
done

REQUESTED_SERVICES="$SERVICES"
[[ -r "$CONFIG_FILE" ]] || die "Configuration du profil absente : exécuter install.sh d'abord."
# shellcheck disable=SC1090
source "$CONFIG_FILE"
SERVICES="${REQUESTED_SERVICES:-${SERVICES:-jellyfin}}"
[[ "$SERVICES" =~ ^(jellyfin|navidrome|audiobookshelf|kavita|immich|romm)(,(jellyfin|navidrome|audiobookshelf|kavita|immich|romm))*$ ]] || die "Liste de services invalide."
IFS=',' read -r -a selected_services <<< "$SERVICES"
declare -A unique_services=()
for service in "${selected_services[@]}"; do
  [[ -z "${unique_services[$service]:-}" ]] || die "Service sélectionné plusieurs fois : $service"
  unique_services[$service]=1
done
[[ "$WAIT_SECONDS" =~ ^[0-9]+$ ]] || die "Délai invalide."
[[ -r "$DATA_DIR/.env" ]] || die "Fichier de variables absent : $DATA_DIR/.env"
# shellcheck disable=SC1090
source "$DATA_DIR/.env"
command -v docker >/dev/null 2>&1 || die "Docker est requis."
command -v curl >/dev/null 2>&1 || die "curl est requis."
docker info >/dev/null 2>&1 || die "Le daemon Docker est arrêté ou inaccessible."

container_names() {
  case "$1" in
    jellyfin) printf '%s\n' divertissement-jellyfin ;;
    navidrome) printf '%s\n' divertissement-navidrome ;;
    audiobookshelf) printf '%s\n' divertissement-audiobookshelf ;;
    kavita) printf '%s\n' divertissement-kavita ;;
    immich) printf '%s\n' divertissement-immich-server divertissement-immich-machine-learning divertissement-immich-valkey divertissement-immich-postgres ;;
    romm) printf '%s\n' divertissement-romm divertissement-romm-db ;;
  esac
}
service_port() {
  case "$1" in
    jellyfin) echo 8096 ;;
    navidrome) echo 4533 ;;
    audiobookshelf) echo 13378 ;;
    kavita) echo 5000 ;;
    immich) echo 2283 ;;
    romm) echo 8080 ;;
  esac
}
check_one() {
  local service="$1" name state port code host
  while IFS= read -r name; do
    [[ -n "$name" ]] || continue
    state="$(docker inspect --format '{{.State.Status}}' "$name" 2>/dev/null || echo absent)"
    [[ "$state" == running ]] || { echo "[ATTENTE] $name : $state."; return 1; }
  done < <(container_names "$service")
  port="$(service_port "$service")"
  host="${BIND_ADDRESS:-127.0.0.1}"
  code="$(curl --silent --output /dev/null --max-time 5 --write-out '%{http_code}' "http://$host:$port/" || true)"
  [[ "$code" =~ ^[23][0-9][0-9]$ ]] || { echo "[ATTENTE] divertissement-$service : HTTP ${code:-aucune réponse} sur $host:$port."; return 1; }
  echo "[OK] divertissement-$service : conteneurs actifs et HTTP $code."
}
deadline=$((SECONDS + WAIT_SECONDS))
while :; do
  remaining=()
  for service in ${SERVICES//,/ }; do check_one "$service" || remaining+=("$service"); done
  if (("${#remaining[@]}" == 0)); then
    echo "[OK] Tous les services sélectionnés sont opérationnels."
    exit 0
  fi
  if (( SECONDS >= deadline )); then die "Délai dépassé. Services non prêts : ${remaining[*]}. Consulter les journaux Docker/Portainer."; fi
  sleep 5
done
