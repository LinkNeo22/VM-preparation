#!/usr/bin/env bash
set -Eeuo pipefail
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
SERVICES="jellyfin,navidrome,audiobookshelf,kavita,immich"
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
[[ "$SERVICES" =~ ^(jellyfin|navidrome|audiobookshelf|kavita|immich)(,(jellyfin|navidrome|audiobookshelf|kavita|immich))*$ ]] || die "Liste de services invalide."
[[ "$WAIT_SECONDS" =~ ^[0-9]+$ ]] || die "Délai invalide."
exec bash "$SCRIPT_DIR/portainer.sh" check --services "$SERVICES" --wait "$WAIT_SECONDS"
