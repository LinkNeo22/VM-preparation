#!/usr/bin/env bash
set -Eeuo pipefail
umask 027
STATE_FILE="/etc/vm-preparation/profiles/reseau/config.env"
DATA_DIR=""
SERVICE="traefik"
FILE_NAME="routes.yaml"
die() { echo "[ERREUR] $*" >&2; exit 1; }
while (($#)); do
  case "$1" in
    --data-dir) (($# >= 2)) || die "Valeur manquante"; DATA_DIR="$2"; shift 2 ;;
    --service) (($# >= 2)) || die "Valeur manquante"; SERVICE="$2"; shift 2 ;;
    --file) (($# >= 2)) || die "Valeur manquante"; FILE_NAME="$2"; shift 2 ;;
    -h|--help) echo "Usage: configure.sh [--data-dir PATH] [--service traefik] [--file routes.yaml]"; exit 0 ;;
    *) die "Option inconnue : $1" ;;
  esac
done
if [[ -z "$DATA_DIR" && -r "$STATE_FILE" ]]; then
  # shellcheck disable=SC1090
  source "$STATE_FILE"
fi
[[ "$SERVICE" == traefik ]] || die "Seule la configuration locale Traefik est prise en charge ; les DNS se configurent depuis leur interface Web et Unbound lors de la préparation."
[[ "$DATA_DIR" = /* && -d "$DATA_DIR/traefik/dynamic" && ! -L "$DATA_DIR/traefik/dynamic" ]] || die "Dossier dynamique Traefik absent ou lien symbolique. Préparer d abord la stack Traefik."
[[ "$FILE_NAME" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*[.]ya?ml$ ]] || die "Nom de fichier YAML invalide."
target="$DATA_DIR/traefik/dynamic/$FILE_NAME"
[[ ! -L "$target" ]] || die "Les liens symboliques sont refusés."
editor="${EDITOR:-nano}"
command -v "$editor" >/dev/null 2>&1 || die "Éditeur introuvable : $editor"
if [[ -e "$target" ]]; then
  [[ -f "$target" ]] || die "La cible existe mais n est pas un fichier."
  cp -a "$target" "$target.backup.$(date +%Y%m%d%H%M%S%N)"
else
  install -m 0640 /dev/null "$target"
fi
"$editor" "$target"
chmod 0640 "$target"
echo "[OK] Fichier enregistré : $target"
echo "[INFO] Traefik surveille le dossier dynamique. Vérifier le chargement dans les journaux de la stack."
