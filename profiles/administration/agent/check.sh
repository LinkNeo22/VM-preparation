#!/usr/bin/env bash
set -Eeuo pipefail
STATE_DIR="/etc/vm-preparation/profiles/administration/agent"
[[ -r "$STATE_DIR/config.env" ]] || { echo "[ERREUR] Portainer Agent non configuré sur cette VM." >&2; exit 1; }
# shellcheck disable=SC1090
source "$STATE_DIR/config.env"
case "${1:-}" in
  "") ;;
  --help|-h) echo "Usage: sudo bash check.sh"; exit 0 ;;
  *) echo "[ERREUR] Option inconnue : $1" >&2; exit 2 ;;
esac
docker info >/dev/null
docker compose --project-name vm-preparation-portainer-agent --env-file "$DATA_DIR/.env" -f "$DATA_DIR/compose.yaml" config --quiet
status="$(docker inspect --format '{{.State.Status}}' portainer_agent 2>/dev/null || true)"
if [[ "$status" == "running" ]]; then
  echo "[OK] Portainer Agent est démarré."
  echo "[INFO] La connexion effective se vérifie dans Portainer Server, sur l'environnement correspondant."
else
  echo "[ERREUR] Portainer Agent est absent ou arrêté (état : ${status:-absent})." >&2
  exit 1
fi
