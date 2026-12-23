#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PROFILES_DIR="$(cd -- "$SCRIPT_DIR/../.." && pwd)"
STANDARDS_SCRIPT="$PROFILES_DIR/standards/prepare-vm-debian.sh"
STATE_DIR="/etc/vm-preparation/profiles/administration/agent"
DATA_DIR=""
BIND_ADDRESS=""
AGENT_PORT="9001"
DOCKER_VOLUMES_DIR=""
AGENT_IMAGE="portainer/agent:lts"
NON_INTERACTIVE=0
CONFIRM_STANDARDS=0
ALLOW_ALL_INTERFACES=0
INSTALL_AGENT=0
FORCE_CONFIG=0

die() { echo "[ERREUR] $*" >&2; exit 1; }
usage() {
  cat <<'EOF'
Portainer Agent — préparation locale d'une VM distante.
Usage: sudo bash install.sh [options]
  --data-dir PATH              Dossier de configuration persistant (absolu)
  --bind IPv4                  Adresse IPv4 LAN sur laquelle publier l'Agent
  --allow-all-interfaces       Confirmer une écoute sur toutes les interfaces
  --port PORT                  Port TCP publié (défaut : 9001)
  --docker-volumes-dir PATH    Chemin hôte des volumes Docker (détection automatique par défaut)
  --install                    Démarrer explicitement le Portainer Agent
  --force-config               Sauvegarder les fichiers avant remplacement
  --confirm-standards          Autoriser Standards en mode non interactif
  --non-interactive            Interdire les questions
  --help
Le mode par défaut prépare et valide le Compose sans démarrer le conteneur.
EOF
}
while (($#)); do
  case "$1" in
    --data-dir) (($# >= 2)) || die "Valeur manquante pour --data-dir"; DATA_DIR="$2"; shift 2;;
    --bind) (($# >= 2)) || die "Valeur manquante pour --bind"; BIND_ADDRESS="$2"; shift 2;;
    --allow-all-interfaces) ALLOW_ALL_INTERFACES=1; shift;;
    --port) (($# >= 2)) || die "Valeur manquante pour --port"; AGENT_PORT="$2"; shift 2;;
    --docker-volumes-dir) (($# >= 2)) || die "Valeur manquante pour --docker-volumes-dir"; DOCKER_VOLUMES_DIR="$2"; shift 2;;
    --install) INSTALL_AGENT=1; shift;;
    --force-config) FORCE_CONFIG=1; shift;;
    --confirm-standards) CONFIRM_STANDARDS=1; shift;;
    --non-interactive) NON_INTERACTIVE=1; shift;;
    -h|--help) usage; exit 0;;
    *) die "Option inconnue : $1";;
  esac
done

(( EUID == 0 )) || die "Exécuter ce script avec sudo ou en root."
[[ "$AGENT_PORT" =~ ^[0-9]+$ ]] || die "Port TCP invalide."
AGENT_PORT="$(python3 - "$AGENT_PORT" <<PY
import sys
port = int(sys.argv[1])
if not 1 <= port <= 65535:
    raise SystemExit(1)
print(port)
PY
)" || die "Port TCP invalide."
if [[ ! -f /etc/prepare-vm-debian/standards-completed ]]; then
  if (( NON_INTERACTIVE )); then
    (( CONFIRM_STANDARDS )) || die "Standards absent : ajouter --confirm-standards."
  elif [[ -t 0 ]]; then
    read -r -p "Exécuter Standards sur cette VM distante avant l'Agent ? [o/N] " answer
    [[ "${answer,,}" == "o" || "${answer,,}" == "oui" ]] || die "Standards est obligatoire."
  else
    die "Standards absent ; confirmer explicitement son exécution."
  fi
  bash "$STANDARDS_SCRIPT" --profile-bootstrap
fi

if { command -v getenforce >/dev/null 2>&1 && [[ "$(getenforce)" == "Enforcing" ]]; } || { [[ -r /sys/fs/selinux/enforce ]] && [[ "$(< /sys/fs/selinux/enforce)" == "1" ]]; }; then
  die "SELinux est en mode Enforcing ; ce bootstrap ne passe pas automatiquement en mode --privileged. Adapter la politique SELinux explicitement ou utiliser une méthode prise en charge."
fi
command -v docker >/dev/null 2>&1 || die "Docker est requis."
docker info >/dev/null 2>&1 || die "Daemon Docker indisponible."
docker_security_options="$(docker info --format "{{json .SecurityOptions}}")"
grep -qi rootless <<< "$docker_security_options" && die "Docker rootless n’est pas pris en charge par ce bootstrap Agent."
docker compose version >/dev/null 2>&1 || die "Plugin Docker Compose absent."

if [[ -z "$DATA_DIR" && $NON_INTERACTIVE -eq 0 && -t 0 ]]; then
  read -r -p "Dossier persistant pour Portainer Agent : " DATA_DIR
fi
[[ "$DATA_DIR" == /* && "$DATA_DIR" != "/" ]] || die "--data-dir absolu obligatoire (et différent de /)."
[[ -d "$(dirname "$DATA_DIR")" ]] || die "Le parent de DATA_DIR doit déjà exister."

if [[ -z "$BIND_ADDRESS" && $NON_INTERACTIVE -eq 0 && -t 0 ]]; then
  read -r -p "IPv4 LAN configurée sur cette VM distante : " BIND_ADDRESS
fi
if [[ -n "$BIND_ADDRESS" ]]; then
  python3 - "$BIND_ADDRESS" <<'PY'
import ipaddress, sys
try:
    address = ipaddress.ip_address(sys.argv[1])
    if address.version != 4 or address.is_loopback or address.is_unspecified or address.is_multicast:
        raise ValueError
except ValueError:
    raise SystemExit("Adresse IPv4 LAN invalide.")
PY
  ip -o -4 addr show | awk '{print $4}' | cut -d/ -f1 | grep -Fxq "$BIND_ADDRESS" || die "Cette IPv4 n'est pas configurée sur la VM distante."
else
  if (( NON_INTERACTIVE )); then
    (( ALLOW_ALL_INTERFACES )) || die "Sans --bind, ajouter --allow-all-interfaces pour confirmer l'écoute sur toutes les interfaces."
  else
    read -r -p "Aucune IPv4 fournie : autoriser l'écoute sur toutes les interfaces ? [o/N] " answer
    [[ "${answer,,}" == "o" || "${answer,,}" == "oui" ]] || die "Fournir --bind ou confirmer --allow-all-interfaces."
    ALLOW_ALL_INTERFACES=1
  fi
  BIND_ADDRESS="0.0.0.0"
fi

if [[ -z "$DOCKER_VOLUMES_DIR" ]]; then
  docker_root="$(docker info --format '{{.DockerRootDir}}')"
  [[ "$docker_root" == /* ]] || die "Impossible de déterminer le Docker Root Dir."
  DOCKER_VOLUMES_DIR="$docker_root/volumes"
fi
[[ "$DOCKER_VOLUMES_DIR" == /* && -d "$DOCKER_VOLUMES_DIR" ]] || die "Le dossier des volumes Docker doit exister et être absolu : $DOCKER_VOLUMES_DIR"
[[ "$AGENT_IMAGE" =~ ^[A-Za-z0-9._/:@-]+$ ]] || die "Référence d'image invalide."

install -d -m 0750 "$DATA_DIR"
tmp_env="$(mktemp)"
trap 'rm -f "$tmp_env"' EXIT
python3 - "$tmp_env" "$BIND_ADDRESS" "$AGENT_PORT" "$DOCKER_VOLUMES_DIR" "$AGENT_IMAGE" <<'PY'
from pathlib import Path
import sys
target, bind, port, volumes, image = sys.argv[1:]
values = {
    "AGENT_BIND_ADDRESS": bind,
    "AGENT_PORT": port,
    "DOCKER_VOLUMES_DIR": volumes,
    "PORTAINER_AGENT_IMAGE": image,
}
def quote(value):
    if "\n" in value or "\r" in value:
        raise SystemExit("Les valeurs Compose ne peuvent pas contenir de saut de ligne.")
    return "'" + value.replace("\\", "\\\\").replace("'", "\\'") + "'"
Path(target).write_text("".join(f"{key}={quote(value)}\n" for key, value in values.items()), encoding="utf-8")
PY

compose_changed=0
if [[ -f "$DATA_DIR/.env" ]] && ! cmp -s "$tmp_env" "$DATA_DIR/.env"; then compose_changed=1; fi
if [[ -f "$DATA_DIR/compose.yaml" ]] && ! cmp -s "$SCRIPT_DIR/compose.yaml" "$DATA_DIR/compose.yaml"; then compose_changed=1; fi
if (( compose_changed )); then
  (( FORCE_CONFIG )) || die "Configuration Agent existante différente ; utiliser --force-config pour sauvegarder avant remplacement."
  backup="${DATA_DIR}.config-backup-$(date -u +%Y%m%dT%H%M%SZ)"
  install -d -m 0700 "$backup"
  [[ ! -f "$DATA_DIR/.env" ]] || cp -a "$DATA_DIR/.env" "$backup/"
  [[ ! -f "$DATA_DIR/compose.yaml" ]] || cp -a "$DATA_DIR/compose.yaml" "$backup/"
  echo "[INFO] Sauvegarde des configurations : $backup"
fi
install -m 0600 "$tmp_env" "$DATA_DIR/.env"
install -m 0640 "$SCRIPT_DIR/compose.yaml" "$DATA_DIR/compose.yaml"
rm -f "$tmp_env"
trap - EXIT

docker compose --project-name vm-preparation-portainer-agent --env-file "$DATA_DIR/.env" -f "$DATA_DIR/compose.yaml" config --quiet
if (( INSTALL_AGENT )); then
  if docker inspect portainer_agent >/dev/null 2>&1; then
    existing_project="$(docker inspect --format '{{ index .Config.Labels "com.docker.compose.project" }}' portainer_agent)"
    [[ "$existing_project" == "vm-preparation-portainer-agent" ]] || die "Un conteneur portainer_agent existe hors de ce projet Compose ; aucune adoption ou suppression automatique."
  fi
  docker compose --project-name vm-preparation-portainer-agent --env-file "$DATA_DIR/.env" -f "$DATA_DIR/compose.yaml" up -d
  echo "[OK] Portainer Agent démarré sur $BIND_ADDRESS:$AGENT_PORT."
  echo "[INFO] Ajoutez immédiatement cet hôte dans Portainer Server (Environments > Add environment > Docker Standalone > Agent)."
else
  echo "[OK] Compose Portainer Agent préparé et validé ; aucun conteneur démarré."
  echo "[INFO] Pour démarrer explicitement l'Agent, relancer avec --install."
fi

install -d -m 0750 "$STATE_DIR"
printf 'DATA_DIR=%q\nAGENT_BIND_ADDRESS=%q\nAGENT_PORT=%q\nDOCKER_VOLUMES_DIR=%q\n' "$DATA_DIR" "$BIND_ADDRESS" "$AGENT_PORT" "$DOCKER_VOLUMES_DIR" > "$STATE_DIR/config.env"
chmod 0600 "$STATE_DIR/config.env"
