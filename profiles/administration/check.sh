#!/usr/bin/env bash
set -Eeuo pipefail
STATE_DIR="/etc/vm-preparation/profiles/administration"
[[ -r "$STATE_DIR/config.env" ]] || { echo "[ERREUR] Profil Administration non configuré." >&2; exit 1; }
# shellcheck disable=SC1090
source "$STATE_DIR/config.env"
REQUIRE_RUNNING=0
PORTAINER_EXPECT_RUNNING="${PORTAINER_EXPECT_RUNNING:-${BOOTSTRAP_PORTAINER:-0}}"
case "${1:-}" in
  "") ;;
  --require-running) REQUIRE_RUNNING=1 ;;
  --help|-h) echo "Usage: sudo bash check.sh [--require-running]"; exit 0 ;;
  *) echo "[ERREUR] Option inconnue : $1" >&2; exit 2 ;;
esac
docker info >/dev/null
echo "=== Conteneurs Administration ==="
docker ps -a --filter "name=administration-" --format 'table {{.Names}}\t{{.Status}}\t{{.Ports}}'
failed=0
declare -A expected=(
  [portainer]="administration-portainer"
  [uptime-kuma]="administration-uptime-kuma"
  [beszel-hub]="administration-beszel"
  [dozzle]="administration-dozzle"
  [netbox]="administration-netbox administration-netbox-worker administration-netbox-postgres administration-netbox-redis administration-netbox-redis-cache"
)
IFS=',' read -r -a selected <<< "$SERVICES"
for service in "${selected[@]}"; do
  [[ "$service" == "portainer" && "$PORTAINER_EXPECT_RUNNING" != "1" ]] && {
    echo "[INFO] Portainer Server est préparé mais son bootstrap local n'a pas été demandé."
    continue
  }
  names="${expected[$service]:-}"
  [[ -n "$names" ]] || continue
  for name in $names; do
    status="$(docker inspect --format '{{.State.Status}}|{{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}' "$name" 2>/dev/null || true)"
    state="${status%%|*}"
    health="${status#*|}"
    if [[ "$state" == "running" ]]; then
      echo "[OK] $name : running (health=$health)"
      [[ "$health" != "unhealthy" ]] || echo "[AVERTISSEMENT] $name est démarré mais son healthcheck est unhealthy." >&2
    elif [[ -z "$status" ]]; then
      echo "[INFO] $name : absent (stack non importée ou non démarrée)"
      (( REQUIRE_RUNNING )) && failed=1
    else
      echo "[AVERTISSEMENT] $name : $status"
      (( REQUIRE_RUNNING )) && failed=1
    fi
  done
done
for compose in "$DATA_DIR"/stacks/*/compose.yaml; do
  [[ -f "$compose" ]] || continue
  docker compose --env-file "$DATA_DIR/.env" -f "$compose" config --quiet
  echo "[OK] Compose valide : $(basename "$(dirname "$compose")")"
done
if (( failed )); then
  echo "[ERREUR] Au moins un conteneur attendu est absent ou arrêté." >&2
  exit 1
fi
echo "[OK] Vérification terminée."
