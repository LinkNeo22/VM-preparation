#!/usr/bin/env bash
set -Eeuo pipefail
DATA_DIR="/opt/homelab/divertissement"
SERVICES=""
WAIT_SECONDS=30
usage() { echo "Usage: sudo bash check.sh [--data-dir PATH] [--services LIST] [--wait SECONDS]"; }
die() { echo "[ERREUR] $*" >&2; exit 1; }
while (($#)); do
  case "$1" in
    --data-dir) (($# >= 2)) || die "Valeur manquante"; DATA_DIR="$2"; shift 2 ;;
    --services) (($# >= 2)) || die "Valeur manquante"; SERVICES="$2"; shift 2 ;;
    --wait) (($# >= 2)) || die "Valeur manquante"; WAIT_SECONDS="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) die "Option inconnue : $1" ;;
  esac
done
[[ "$DATA_DIR" = /* ]] || die "Le chemin doit être absolu."
[[ "$WAIT_SECONDS" =~ ^[0-9]+$ ]] || die "Délai invalide."
[[ -f "$DATA_DIR/compose.yaml" && -f "$DATA_DIR/.env" ]] || die "Stack ou .env absent dans $DATA_DIR."
command -v docker >/dev/null 2>&1 || die "Docker est absent."
docker compose version >/dev/null 2>&1 || die "Docker Compose V2 requis."
command -v curl >/dev/null 2>&1 || die "curl est requis pour le contrôle HTTP."
cd "$DATA_DIR"
set -a
# shellcheck disable=SC1091
source ./.env
set +a
SERVICES="${SERVICES:-${COMPOSE_PROFILES:-jellyfin}}"
[[ "$SERVICES" =~ ^(jellyfin|navidrome|audiobookshelf|kavita)(,(jellyfin|navidrome|audiobookshelf|kavita))*$ ]] || die "Liste de services invalide."
docker compose config --quiet
running="$(docker compose ps --services --status running)"
failed=0
for service in ${SERVICES//,/ }; do
  if ! grep -Fxq "$service" <<< "$running"; then
    echo "[ECHEC] $service : conteneur absent ou arrêté."
    docker compose logs --tail=30 "$service" 2>/dev/null || true
    failed=1
    continue
  fi
  case "$service" in
    jellyfin) port=8096 ;;
    navidrome) port=4533 ;;
    audiobookshelf) port=13378 ;;
    kavita) port=5000 ;;
  esac
  host="$BIND_ADDRESS"
  [[ "$host" == "0.0.0.0" ]] && host="127.0.0.1"
  ready=0
  for ((attempt=0; attempt<WAIT_SECONDS; attempt++)); do
    code="$(curl --silent --output /dev/null --max-time 3 --write-out '%{http_code}' "http://$host:$port/" || true)"
    if [[ "$code" =~ ^[1-4][0-9][0-9]$ ]]; then ready=1; break; fi
    sleep 1
  done
  if (( ready )); then
    echo "[OK] $service : conteneur actif, HTTP $code sur $host:$port."
  else
    echo "[ECHEC] $service : aucune réponse HTTP sur $host:$port après ${WAIT_SECONDS}s."
    docker compose logs --tail=30 "$service" 2>/dev/null || true
    failed=1
  fi
done
(( failed == 0 )) || exit 1
echo "[OK] Tous les services sélectionnés répondent en HTTP."
