#!/usr/bin/env bash
set -Eeuo pipefail

DATA_DIR="/opt/homelab/divertissement"
SERVICES="jellyfin"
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
[[ "$SERVICES" =~ ^(jellyfin|navidrome|audiobookshelf|kavita)(,(jellyfin|navidrome|audiobookshelf|kavita))*$ ]] || die "Liste de services invalide."
[[ -f "$DATA_DIR/.env" ]] || die "Fichier .env absent dans $DATA_DIR."
command -v docker >/dev/null 2>&1 || die "Docker est absent."
docker info >/dev/null 2>&1 || die "Le daemon Docker n'est pas accessible."
command -v curl >/dev/null 2>&1 || die "curl est requis."

get_env() { awk -F= -v key="$1" '$1 == key { sub(/^[^=]*=/, ""); print; exit }' "$DATA_DIR/.env"; }
BIND_ADDRESS="$(get_env BIND_ADDRESS)"
[[ -n "$BIND_ADDRESS" ]] || die "BIND_ADDRESS absent du fichier .env."
python3 - "$BIND_ADDRESS" <<'PY'
import ipaddress, sys
try:
    ip = ipaddress.ip_address(sys.argv[1])
    if ip.version != 4 or ip.is_unspecified or ip.is_multicast:
        raise ValueError()
except ValueError:
    raise SystemExit("BIND_ADDRESS n'est pas une IPv4 utilisable.")
PY

failed=0
for service in ${SERVICES//,/ }; do
  [[ -f "$DATA_DIR/stacks/$service/compose.yaml" ]] || die "Stack $service non préparée."
  case "$service" in
    jellyfin) name="divertissement-jellyfin"; port=8096 ;;
    navidrome) name="divertissement-navidrome"; port=4533 ;;
    audiobookshelf) name="divertissement-audiobookshelf"; port=13378 ;;
    kavita) name="divertissement-kavita"; port=5000 ;;
  esac

  status="$(docker inspect --format '{{.State.Status}}' "$name" 2>/dev/null || true)"
  if [[ "$status" != "running" ]]; then
    echo "[ECHEC] $service : conteneur $name absent ou non démarré (état : ${status:-absent})."
    docker logs --tail=30 "$name" 2>/dev/null || true
    failed=1
    continue
  fi

  ready=0
  code=""
  for ((attempt=0; attempt<=WAIT_SECONDS; attempt++)); do
    code="$(curl --silent --output /dev/null --max-time 3 --write-out '%{http_code}' "http://127.0.0.1:$port/" || true)"
    if [[ "$code" =~ ^[23][0-9][0-9]$ ]]; then ready=1; break; fi
    (( attempt == WAIT_SECONDS )) || sleep 1
  done
  if (( ready )); then
    echo "[OK] $service : conteneur actif, HTTP $code sur 127.0.0.1:$port."
  else
    echo "[ECHEC] $service : aucune réponse HTTP saine sur 127.0.0.1:$port après ${WAIT_SECONDS}s."
    docker logs --tail=30 "$name" 2>/dev/null || true
    failed=1
  fi
done

(( failed == 0 )) || exit 1
echo "[OK] Tous les services sélectionnés sont démarrés et répondent en HTTP."
