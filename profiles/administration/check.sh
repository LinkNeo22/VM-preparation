#!/usr/bin/env bash
set -Eeuo pipefail
STATE_DIR="/etc/vm-preparation/profiles/administration"
[[ -r "$STATE_DIR/config.env" ]] || { echo "[ERREUR] Profil Administration non configuré." >&2; exit 1; }
# shellcheck disable=SC1090
source "$STATE_DIR/config.env"
docker info >/dev/null
docker ps -a --filter "name=administration-" --format 'table {{.Names}}\t{{.Status}}\t{{.Ports}}'
for compose in "$DATA_DIR"/stacks/*/compose.yaml; do
  [[ -f "$compose" ]] || continue
  docker compose --env-file "$DATA_DIR/.env" -f "$compose" config --quiet
  echo "[OK] Compose valide : $(basename "$(dirname "$compose")")"
done
