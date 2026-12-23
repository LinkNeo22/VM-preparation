#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PROFILE=""
usage() {
  cat <<'EOF'
Sélecteur des profils spécialisés VM-preparation.

Usage:
  sudo bash profiles/install-profile.sh --list-profiles
  sudo bash profiles/install-profile.sh --profile divertissement [options du profil]

Si aucun profil n'est précisé, un menu interactif est proposé.
Les options après --profile sont transmises au script install.sh du profil.
EOF
}
if [[ "${1:-}" == "--list-profiles" || "${1:-}" == "--list" ]]; then
  printf '%s\n' administration divertissement
  exit 0
fi
if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
  usage
  exit 0
fi
if [[ "${1:-}" == "--profile" ]]; then
  (($# >= 2)) || { usage >&2; exit 2; }
  PROFILE="$2"
  shift 2
  [[ "${1:-}" == "--" ]] && shift
else
  [[ -t 0 ]] || { usage >&2; echo "[ERREUR] --profile est obligatoire en mode non interactif." >&2; exit 2; }
  echo "Profils spécialisés disponibles :"
  echo "  1. Administration (Portainer, supervision, outils de diagnostic)"
  echo "  2. Divertissement (Jellyfin, Navidrome, Audiobookshelf, Kavita, Immich, RomM)"
  read -r -p "Choisir un profil [1] : " choice
  choice="${choice:-1}"
  case "$choice" in
    1) PROFILE="administration" ;;
    2) PROFILE="divertissement" ;;
    *) echo "[ERREUR] Choix invalide." >&2; exit 2 ;;
  esac
fi
case "$PROFILE" in
  administration)
    exec bash "$SCRIPT_DIR/administration/install.sh" "$@"
    ;;
  divertissement)
    exec bash "$SCRIPT_DIR/divertissement/install.sh" "$@"
    ;;
  *)
    echo "[ERREUR] Profil inconnu : $PROFILE" >&2
    usage >&2
    exit 2
    ;;
esac
