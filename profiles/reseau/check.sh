#!/usr/bin/env bash
set -Eeuo pipefail
CONFIG_FILE="/etc/vm-preparation/profiles/reseau/config.env"
[[ -r "$CONFIG_FILE" ]] || { echo "[ERREUR] Profil Réseau non préparé."; exit 1; }
# shellcheck disable=SC1090
source "$CONFIG_FILE"
command -v docker >/dev/null || { echo "[ERREUR] Docker absent."; exit 1; }
docker info >/dev/null 2>&1 || { echo "[ERREUR] Daemon Docker arrêté."; exit 1; }
docker compose --env-file "$DATA_DIR/.env" -f "$DATA_DIR/stacks/$SERVICES/compose.yaml" config --quiet
echo "[OK] Compose $SERVICES valide."
if docker ps --format '{{.Names}}' | grep -Fxq "reseau-$SERVICES"; then
 docker inspect --format 'État du conteneur : {{.State.Status}}' "reseau-$SERVICES"
else
 echo "[INFO] Stack préparée mais non déployée (mode prepare)."
fi
