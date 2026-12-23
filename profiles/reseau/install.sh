#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

VERSION="0.2.0"
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PROFILE_STATE_DIR="/etc/vm-preparation/profiles/reseau"
CONFIG_FILE="$PROFILE_STATE_DIR/config.env"
DATA_DIR=""
BIND_ADDRESS=""
SERVICES=""
NON_INTERACTIVE=0
DRY_RUN=0
FORCE_CONFIG=0
CONFIRM_STANDARDS=0
ALLOW_ALL_INTERFACES=0
CONFIRM_CREATE_DATA_DIRS=0

die() { echo "[ERREUR] $*" >&2; exit 1; }
log() { echo "[INFO] $*"; }

# Charger les choix précédents avant les arguments : les arguments CLI restent prioritaires.
if [[ -r "$CONFIG_FILE" ]]; then
  # shellcheck disable=SC1090
  source "$CONFIG_FILE"
fi

usage() {
  cat <<'EOF'
Profil Réseau — DNS filtrant (AdGuard/Pi-hole/Technitium) ou récursif (Unbound).
Usage: sudo bash install.sh [options]
  --services SERVICE       adguardhome, pihole, technitium ou unbound (un seul)
  --data-dir PATH          Racine persistante des configurations (à choisir)
  --bind IPv4              IPv4 LAN attribuée à cette VM
  --allow-all-interfaces   Confirmer la publication sur toutes les interfaces
  --confirm-standards      Autoriser Standards en mode non interactif
  --confirm-create-data-dirs Autoriser la création de DATA_DIR
  --force-config           Sauvegarder puis remplacer les fichiers générés
  --dry-run                Simuler sans modification
  --non-interactive        Interdire les questions interactives
  --version --help
Un seul DNS principal (port 53) par VM ; Unbound utilise le port complémentaire 5335.
Cette version prépare les stacks sans démarrer de conteneur ni modifier le DNS de Debian.
EOF
}

while (($#)); do
  case "$1" in
    --services) (($# >= 2)) || die "Valeur manquante pour --services"; SERVICES="$2"; shift 2 ;;
    --data-dir) (($# >= 2)) || die "Valeur manquante pour --data-dir"; DATA_DIR="$2"; shift 2 ;;
    --bind) (($# >= 2)) || die "Valeur manquante pour --bind"; BIND_ADDRESS="$2"; shift 2 ;;
    --allow-all-interfaces) ALLOW_ALL_INTERFACES=1; shift ;;
    --confirm-standards) CONFIRM_STANDARDS=1; shift ;;
    --confirm-create-data-dirs) CONFIRM_CREATE_DATA_DIRS=1; shift ;;
    --force-config) FORCE_CONFIG=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    --non-interactive) NON_INTERACTIVE=1; shift ;;
    --version) echo "$VERSION"; exit 0 ;;
    -h|--help) usage; exit 0 ;;
    *) die "Option inconnue : $1" ;;
  esac
done

if [[ -z "$SERVICES" && $NON_INTERACTIVE -eq 0 && -t 0 ]]; then
  echo "Choisir un serveur DNS principal :"
  echo "  1. AdGuard Home"
  echo "  2. Pi-hole"
  echo "  3. Technitium DNS"
  echo "  4. Unbound (résolveur récursif complémentaire)"
  read -r -p "Choix [1-3] : " choice
  case "${choice:-1}" in
    1) SERVICES=adguardhome ;;
    2) SERVICES=pihole ;;
    3) SERVICES=technitium ;;
    4) SERVICES=unbound ;;
    *) die "Choix invalide." ;;
  esac
fi
[[ "$SERVICES" =~ ^(adguardhome|pihole|technitium|unbound)$ ]] || die "Choisir exactement un service : adguardhome, pihole, technitium ou unbound."

if [[ -z "$DATA_DIR" && $NON_INTERACTIVE -eq 0 && -t 0 ]]; then
  read -r -p "Racine persistante des configurations réseau (chemin absolu) : " DATA_DIR
fi
[[ "$DATA_DIR" = /* ]] || die "--data-dir est obligatoire et doit être absolu."
[[ -d "$(dirname "$DATA_DIR")" ]] || die "Le parent de DATA_DIR doit déjà exister."
python3 - "$DATA_DIR" <<'PY'
import sys
path=sys.argv[1]
allowed=set("/_.- ")
if not path.startswith("/") or any(not (c.isalnum() or c in allowed) for c in path):
    raise SystemExit("DATA_DIR doit contenir uniquement lettres, chiffres, espaces, /, _, . et -.")
PY

if [[ -z "$BIND_ADDRESS" && $NON_INTERACTIVE -eq 0 && -t 0 ]]; then
  read -r -p "IPv4 LAN attribuée à cette VM (vide = toutes interfaces) : " BIND_ADDRESS
fi
if [[ -z "$BIND_ADDRESS" && $ALLOW_ALL_INTERFACES -eq 0 ]]; then
  if (( NON_INTERACTIVE )) || [[ ! -t 0 ]]; then
    die "Fournir --bind ou confirmer --allow-all-interfaces."
  fi
  read -r -p "ATTENTION : publication sur toutes les interfaces. Confirmer ? [o/N] " answer
  [[ "${answer,,}" == o || "${answer,,}" == oui ]] || die "Installation annulée."
  ALLOW_ALL_INTERFACES=1
fi
if [[ -n "$BIND_ADDRESS" ]]; then
  command -v ip >/dev/null 2>&1 || die "iproute2 requis."
  python3 - "$BIND_ADDRESS" <<'PY'
import ipaddress,sys
try:
    address=ipaddress.ip_address(sys.argv[1])
    if address.version != 4 or address.is_loopback or address.is_unspecified or address.is_multicast:
        raise ValueError()
except ValueError:
    raise SystemExit("Adresse IPv4 LAN invalide.")
PY
  ip -o -4 addr show | awk '{split($4,a,"/");print a[1]}' | grep -Fxq "$BIND_ADDRESS" || die "Cette IPv4 n'est pas attribuée à la VM."
fi

if (( DRY_RUN )); then
  log "DRY-RUN : service=$SERVICES ; données=$DATA_DIR ; liaison=${BIND_ADDRESS:-toutes interfaces}"
  exit 0
fi
[[ $EUID -eq 0 ]] || die "Exécuter avec sudo."
install -d -m 0700 "$PROFILE_STATE_DIR"
LOG_FILE="/var/log/profile-reseau.log"
touch "$LOG_FILE"
chmod 0600 "$LOG_FILE"
exec > >(tee -a "$LOG_FILE") 2>&1
exec 9>/run/lock/profile-reseau.lock
flock -n 9 || die "Une installation Réseau est déjà en cours."

STANDARDS_SCRIPT="$SCRIPT_DIR/../standards/prepare-vm-debian.sh"
STANDARDS_MARKER="/etc/prepare-vm-debian/standards-completed"
[[ -r "$STANDARDS_SCRIPT" ]] || die "Script Standards absent."
if [[ ! -f "$STANDARDS_MARKER" ]]; then
  if (( CONFIRM_STANDARDS == 0 )); then
    if (( NON_INTERACTIVE )) || [[ ! -t 0 ]]; then
      die "Ajouter --confirm-standards pour autoriser le socle commun en mode non interactif."
    fi
    read -r -p "Standards va préparer Debian et installer Docker si nécessaire. Continuer ? [o/N] " answer
    [[ "${answer,,}" == o || "${answer,,}" == oui ]] || die "Annulé."
  fi
fi
bash "$STANDARDS_SCRIPT" --profile-bootstrap
[[ -f "$STANDARDS_MARKER" ]] || die "Standards n'a pas confirmé sa réussite."
# shellcheck disable=SC1091
source /etc/os-release
[[ "$ID" == debian && ( "$VERSION_ID" == 12 || "$VERSION_ID" == 13 ) ]] || die "Debian 12 ou 13 requis."
command -v docker >/dev/null && docker info >/dev/null 2>&1 || die "Docker doit être installé et actif."
docker compose version >/dev/null 2>&1 || die "Docker Compose V2 requis."
for command_name in python3 ss ip; do command -v "$command_name" >/dev/null || die "Commande requise absente : $command_name"; done

if [[ -e "$DATA_DIR" && ! -d "$DATA_DIR" ]]; then die "DATA_DIR existe mais n'est pas un dossier."; fi
if [[ ! -d "$DATA_DIR" ]]; then
  if (( CONFIRM_CREATE_DATA_DIRS == 0 )); then
    if (( NON_INTERACTIVE )) || [[ ! -t 0 ]]; then die "DATA_DIR absent. Ajouter --confirm-create-data-dirs après vérification."; fi
    read -r -p "Créer le dossier $DATA_DIR ? [o/N] " answer
    [[ "${answer,,}" == o || "${answer,,}" == oui ]] || die "Création annulée."
  fi
  install -d -m 0750 "$DATA_DIR"
fi

case "$SERVICES" in
  adguardhome) ports=(53 3000 80) ;;
  pihole) ports=(53 80) ;;
  technitium) ports=(53 5380 53443) ;;
  unbound) ports=(5335) ;;
esac
expected_container="reseau-$SERVICES"
if ! docker ps --format '{{.Names}}' | grep -Fxq "$expected_container"; then
  for port in "${ports[@]}"; do
    if ss -H -lntu "sport = :$port" | grep -q . || docker ps --format '{{.Ports}}' | grep -Fq ":$port->"; then
      die "Port $port déjà utilisé par un service hôte ou un conteneur. Identifier le conflit avant de poursuivre ; aucune désactivation automatique."
    fi
  done
else
  log "Stack existante $expected_container détectée ; ses ports seront réutilisés."
fi

if [[ -f "$DATA_DIR/.env" && $FORCE_CONFIG -eq 0 ]]; then
  existing_data="$(sed -n 's/^DATA_DIR=//p' "$DATA_DIR/.env" | head -n 1)"
  existing_bind="$(sed -n 's/^BIND_ADDRESS=//p' "$DATA_DIR/.env" | head -n 1)"
  [[ "$existing_data" == "$DATA_DIR" && "$existing_bind" == "$BIND_ADDRESS" ]] || die "Le .env existant contient d'autres paramètres. Sauvegarder puis relancer avec --force-config."
  if [[ "$SERVICES" == pihole ]] && ! grep -q '^PIHOLE_WEBPASSWORD=..*' "$DATA_DIR/.env"; then
    die "Le secret Pi-hole manque dans le .env existant. Sauvegarder puis utiliser --force-config."
  fi
else
  old_password=""
  if [[ -f "$DATA_DIR/.env" ]]; then
    cp -a "$DATA_DIR/.env" "$DATA_DIR/.env.backup.$(date +%Y%m%d%H%M%S)"
    old_password="$(sed -n 's/^PIHOLE_WEBPASSWORD=//p' "$DATA_DIR/.env" | head -n 1)"
  fi
  env_tmp="$DATA_DIR/.env.tmp.$$"
  {
    printf 'DATA_DIR=%s\n' "$DATA_DIR"
    printf 'BIND_ADDRESS=%s\n' "$BIND_ADDRESS"
    if [[ "$SERVICES" == pihole ]]; then
      if [[ -z "$old_password" ]]; then
        command -v openssl >/dev/null || die "openssl requis pour générer le secret Pi-hole."
        old_password="$(openssl rand -hex 24)"
      fi
      printf 'PIHOLE_WEBPASSWORD=%s\n' "$old_password"
    fi
  } > "$env_tmp"
  chmod 0600 "$env_tmp"
  mv "$env_tmp" "$DATA_DIR/.env"
fi

mkdir -p "$DATA_DIR/stacks/$SERVICES"
case "$SERVICES" in
  adguardhome) install -d -m 0750 "$DATA_DIR/adguardhome/work" "$DATA_DIR/adguardhome/conf" ;;
  pihole) install -d -m 0750 "$DATA_DIR/pihole/etc-pihole" "$DATA_DIR/pihole/etc-dnsmasq.d" ;;
  technitium) install -d -m 0750 "$DATA_DIR/technitium/config" ;;
  unbound) install -d -o 1000 -g 1000 -m 0750 "$DATA_DIR/unbound/conf" ;;
esac
if [[ "$SERVICES" == unbound ]]; then
  unbound_conf_source="$SCRIPT_DIR/stacks/unbound/unbound.conf"
  unbound_conf_target="$DATA_DIR/unbound/conf/unbound.conf"
  [[ -r "$unbound_conf_source" ]] || die "Configuration Unbound modèle absente."
  docker_bridge_cidr="$(docker network inspect bridge --format '{{(index .IPAM.Config 0).Subnet}}' 2>/dev/null || true)"
  [[ -n "$docker_bridge_cidr" ]] || die "Impossible de détecter le sous-réseau du bridge Docker."
  lan_interface_cidr=""
  if [[ -n "$BIND_ADDRESS" ]]; then
    lan_interface_cidr="$(ip -o -4 addr show | awk -v target="$BIND_ADDRESS" '{split($4,a,"/"); if (a[1] == target) {print $4; exit}}')"
    [[ -n "$lan_interface_cidr" ]] || die "Impossible de détecter le préfixe réseau de BIND_ADDRESS."
  fi
  unbound_conf_tmp="$unbound_conf_target.tmp.$$"
  python3 - "$unbound_conf_source" "$unbound_conf_tmp" "$docker_bridge_cidr" "$lan_interface_cidr" <<'PY'
import ipaddress, pathlib, sys
template_path, output_path, docker_raw, lan_raw = sys.argv[1:]
try:
    docker_network = ipaddress.ip_network(docker_raw, strict=False)
    if not docker_network.is_private:
        raise ValueError("Le sous-réseau bridge Docker détecté n'est pas privé.")
    lan_network = None
    if lan_raw:
        interface = ipaddress.ip_interface(lan_raw)
        if interface.version != 4 or not interface.ip.is_private or not interface.network.is_private:
            raise ValueError("BIND_ADDRESS doit appartenir à un réseau IPv4 privé pour Unbound.")
        lan_network = interface.network
except ValueError as exc:
    raise SystemExit(f"Configuration réseau Unbound invalide : {exc}")
config = pathlib.Path(template_path).read_text(encoding="utf-8")
config = config.replace("__DOCKER_BRIDGE_CIDR__", str(docker_network))
lan_rule = f"  access-control: {lan_network} allow" if lan_network else ""
config = config.replace("#__LAN_ACCESS_CONTROL__", lan_rule)
if "__DOCKER_BRIDGE_CIDR__" in config or "__LAN_ACCESS_CONTROL__" in config:
    raise SystemExit("Un marqueur de configuration Unbound n'a pas été remplacé.")
pathlib.Path(output_path).write_text(config, encoding="utf-8")
PY
  chown 1000:1000 "$unbound_conf_tmp"
  chmod 0640 "$unbound_conf_tmp"
  if [[ -e "$unbound_conf_target" ]]; then
    if cmp -s "$unbound_conf_tmp" "$unbound_conf_target"; then
      rm -f "$unbound_conf_tmp"
    elif (( FORCE_CONFIG )); then
      cp -a "$unbound_conf_target" "$unbound_conf_target.backup.$(date +%Y%m%d%H%M%S)"
      mv "$unbound_conf_tmp" "$unbound_conf_target"
    else
      rm -f "$unbound_conf_tmp"
      die "Configuration Unbound existante différente. Sauvegarder puis utiliser --force-config."
    fi
  else
    mv "$unbound_conf_tmp" "$unbound_conf_target"
  fi
  unbound_key="$DATA_DIR/unbound/conf/root.key"
  if [[ ! -e "$unbound_key" ]]; then
    install -o 1000 -g 1000 -m 0640 /dev/null "$unbound_key"
  elif [[ ! -f "$unbound_key" || "$(stat -c '%u' "$unbound_key")" != 1000 ]]; then
    die "root.key doit être un fichier possédé par l'UID 1000 du conteneur Unbound."
  fi
fi

source_file="$SCRIPT_DIR/stacks/$SERVICES/compose.yaml"
[[ -r "$source_file" ]] || die "Compose modèle absent : $source_file"
target="$DATA_DIR/stacks/$SERVICES/compose.yaml"
if [[ -e "$target" ]]; then
  if cmp -s "$source_file" "$target"; then
    log "Compose existant identique au modèle : réutilisation sans modification."
  elif (( FORCE_CONFIG )); then
    cp -a "$target" "$target.backup.$(date +%Y%m%d%H%M%S)"
    cp "$source_file" "$target"
  else
    die "Compose existant différent du modèle : $target. Sauvegarder puis utiliser --force-config."
  fi
else
  cp "$source_file" "$target"
fi
chmod 0640 "$target"
docker compose --env-file "$DATA_DIR/.env" -f "$target" config --quiet || die "Compose invalide."

config_tmp="$CONFIG_FILE.tmp.$$"
{
  printf 'DATA_DIR=%q\n' "$DATA_DIR"
  printf 'BIND_ADDRESS=%q\n' "$BIND_ADDRESS"
  printf 'SERVICES=%q\n' "$SERVICES"
} > "$config_tmp"
chmod 0600 "$config_tmp"
mv "$config_tmp" "$CONFIG_FILE"

COMMON_DIR="$SCRIPT_DIR/../common"
prepare_output="$(python3 "$COMMON_DIR/deployment.py" prepare --data-dir "$DATA_DIR" --profile reseau --services "$SERVICES")"
printf '%s\n' "$prepare_output"
bundle="$(sed -n 's/^\[OK\] Déploiement préparé : //p' <<< "$prepare_output" | tail -n 1)"
[[ -d "$bundle" ]] || die "Dossier de déploiement introuvable."
python3 "$COMMON_DIR/verify-target.py" --directory "$bundle"
log "Préparation terminée. Aucun conteneur DNS n'a été démarré et aucun résolveur système n'a été modifié."
log "Dossier prêt à exporter : $bundle"
