#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

VERSION="0.5.0"
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PROFILE_STATE_DIR="/etc/vm-preparation/profiles/reseau"
CONFIG_FILE="$PROFILE_STATE_DIR/config.env"
DATA_DIR=""
BIND_ADDRESS=""
BIND_ADDRESS_ARGUMENT=0
SERVICES=""
MODE="prepare"
PORTAINER_URL=""
ENDPOINT_ID=""
API_KEY_FILE=""
CA_CERT=""
CHECK=0
CONFIRM_IMPORT=0
NON_INTERACTIVE=0
DRY_RUN=0
FORCE_CONFIG=0
CONFIRM_STANDARDS=0
ALLOW_ALL_INTERFACES=0
CONFIRM_CREATE_DATA_DIRS=0
CONFIRM_DHCP_AUTHORITY=0
KEA_INTERFACE=""
KEA_SUBNET=""
KEA_POOL=""
KEA_ROUTER=""
KEA_DNS=""
KEA_VALID_LIFETIME=3600

die() { echo "[ERREUR] $*" >&2; exit 1; }
log() { echo "[INFO] $*"; }

# Charger les choix précédents avant les arguments : les arguments CLI restent prioritaires.
if [[ -r "$CONFIG_FILE" ]]; then
  # shellcheck disable=SC1090
  source "$CONFIG_FILE"
fi
# Ne pas réutiliser automatiquement le dernier choix : chaque exécution est indépendante.
SERVICES=""

usage() {
  cat <<'EOF'
Profil Réseau — services DNS, DHCP et reverse proxy facultatifs.
Usage: sudo bash install.sh [options]
  --mode MODE              prepare (défaut) ou direct (import immédiat dans Portainer)
  --services SERVICE       un service facultatif, ou none pour ne rien préparer
  Services : adguardhome, pihole, technitium, unbound, nginx-proxy-manager, traefik, kea
  --data-dir PATH          Racine persistante des configurations (à choisir)
  --bind IPv4              IPv4 LAN attribuée à cette VM
  --allow-all-interfaces   Confirmer la publication sur toutes les interfaces
  --kea-interface NAME     Interface LAN de Kea DHCPv4
  --kea-subnet CIDR        Sous-réseau IPv4 servi par Kea
  --kea-pool RANGE         Plage IPv4 début-fin
  --kea-router IPv4        Passerelle annoncée aux clients
  --kea-dns LIST           Serveurs DNS IPv4 séparés par des virgules
  --kea-valid-lifetime N  Durée des baux en secondes (défaut : 3600)
  --confirm-dhcp-authority Confirmer qu’aucun autre DHCP ne distribuera de baux
  --confirm-standards      Autoriser Standards en mode non interactif
  --confirm-create-data-dirs Autoriser la création de DATA_DIR et des sous-dossiers de service
  --portainer-url URL      URL HTTPS de Portainer Server (mode direct)
  --endpoint-id ID         Endpoint Docker Portainer (mode direct)
  --api-key-file FILE      Fichier local protégé du jeton API Portainer
  --ca-cert FILE           CA privée facultative (TLS reste vérifié)
  --confirm-import         Confirmer l’import en mode non interactif
  --check                  Vérifier toutes les stacks préparées
  --force-config           Sauvegarder puis remplacer les fichiers générés
  --dry-run                Simuler sans modification
  --non-interactive        Interdire les questions interactives
  --version --help
DNS principal : un seul choix ; reverse proxy : un seul choix. Unbound est complémentaire. Kea DHCPv4 est indépendant.
Le mode prepare ne démarre aucun conteneur ; le mode direct importe les stacks via Portainer.
EOF
}

while (($#)); do
  case "$1" in
    --mode) (($# >= 2)) || die "Valeur manquante pour --mode"; MODE="$2"; shift 2 ;;
    --services) (($# >= 2)) || die "Valeur manquante pour --services"; SERVICES="$2"; shift 2 ;;
    --data-dir) (($# >= 2)) || die "Valeur manquante pour --data-dir"; DATA_DIR="$2"; shift 2 ;;
    --bind) (($# >= 2)) || die "Valeur manquante pour --bind"; BIND_ADDRESS="$2"; BIND_ADDRESS_ARGUMENT=1; shift 2 ;;
    --allow-all-interfaces) ALLOW_ALL_INTERFACES=1; shift ;;
    --kea-interface) (($# >= 2)) || die "Valeur manquante pour --kea-interface"; KEA_INTERFACE="$2"; shift 2 ;;
    --kea-subnet) (($# >= 2)) || die "Valeur manquante pour --kea-subnet"; KEA_SUBNET="$2"; shift 2 ;;
    --kea-pool) (($# >= 2)) || die "Valeur manquante pour --kea-pool"; KEA_POOL="$2"; shift 2 ;;
    --kea-router) (($# >= 2)) || die "Valeur manquante pour --kea-router"; KEA_ROUTER="$2"; shift 2 ;;
    --kea-dns) (($# >= 2)) || die "Valeur manquante pour --kea-dns"; KEA_DNS="$2"; shift 2 ;;
    --kea-valid-lifetime) (($# >= 2)) || die "Valeur manquante pour --kea-valid-lifetime"; KEA_VALID_LIFETIME="$2"; shift 2 ;;
    --confirm-dhcp-authority) CONFIRM_DHCP_AUTHORITY=1; shift ;;
    --confirm-standards) CONFIRM_STANDARDS=1; shift ;;
    --confirm-create-data-dirs) CONFIRM_CREATE_DATA_DIRS=1; shift ;;
    --portainer-url) (($# >= 2)) || die "Valeur manquante pour --portainer-url"; PORTAINER_URL="$2"; shift 2 ;;
    --endpoint-id) (($# >= 2)) || die "Valeur manquante pour --endpoint-id"; ENDPOINT_ID="$2"; shift 2 ;;
    --api-key-file) (($# >= 2)) || die "Valeur manquante pour --api-key-file"; API_KEY_FILE="$2"; shift 2 ;;
    --ca-cert) (($# >= 2)) || die "Valeur manquante pour --ca-cert"; CA_CERT="$2"; shift 2 ;;
    --confirm-import) CONFIRM_IMPORT=1; shift ;;
    --check) CHECK=1; shift ;;
    --force-config) FORCE_CONFIG=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    --non-interactive) NON_INTERACTIVE=1; shift ;;
    --version) echo "$VERSION"; exit 0 ;;
    -h|--help) usage; exit 0 ;;
    *) die "Option inconnue : $1" ;;
  esac
done

[[ "$MODE" == prepare || "$MODE" == direct ]] || die "--mode doit être prepare ou direct."
if (( CHECK )); then exec bash "$SCRIPT_DIR/check.sh"; fi
if [[ "$SERVICES" == none || "$SERVICES" == aucun || ( -z "$SERVICES" && ( NON_INTERACTIVE == 1 || ! -t 0 ) ) ]]; then
  log "Aucun service sélectionné ; aucune modification effectuée."
  exit 0
fi
if [[ "$MODE" == direct ]] && (( DRY_RUN == 0 )); then
  if [[ -z "$PORTAINER_URL" && $NON_INTERACTIVE -eq 0 && -t 0 ]]; then read -r -p "URL HTTPS de Portainer Server : " PORTAINER_URL; fi
  [[ "$PORTAINER_URL" =~ ^https://[^/[:space:]]+(:[0-9]+)?(/[^[:space:]]*)?$ ]] || die "Une URL HTTPS Portainer valide est obligatoire en mode direct."
  if [[ -z "$ENDPOINT_ID" && $NON_INTERACTIVE -eq 0 && -t 0 ]]; then read -r -p "Identifiant de l’endpoint Docker Portainer : " ENDPOINT_ID; fi
  [[ "$ENDPOINT_ID" =~ ^[0-9]+$ ]] || die "Un --endpoint-id numérique est obligatoire en mode direct."
  if [[ -n "$API_KEY_FILE" ]]; then
    [[ -f "$API_KEY_FILE" && ! -L "$API_KEY_FILE" ]] || die "Fichier API key absent ou lien symbolique refusé."
    api_key_mode="$(stat -c '%a' "$API_KEY_FILE")"
    (( (8#$api_key_mode & 077) == 0 )) || die "Le fichier API key doit être protégé en 0600."
  fi
  if (( NON_INTERACTIVE )) && { [[ -z "$API_KEY_FILE" ]] || (( CONFIRM_IMPORT == 0 )); }; then die "En mode direct non interactif, fournir --api-key-file et --confirm-import."; fi
  if [[ -n "$CA_CERT" ]]; then [[ -r "$CA_CERT" && -f "$CA_CERT" ]] || die "Certificat CA absent ou illisible."; fi
fi
if [[ -z "$SERVICES" && $NON_INTERACTIVE -eq 0 && -t 0 ]]; then
  echo "Services facultatifs du profil Réseau :"
  echo "  1. AdGuard Home (DNS principal)"
  echo "  2. Pi-hole (DNS principal)"
  echo "  3. Technitium DNS (DNS principal)"
  echo "  4. Unbound (résolveur récursif complémentaire)"
  echo "  5. Nginx Proxy Manager (reverse proxy)"
  echo "  6. Traefik (reverse proxy)"
  echo "  7. Kea DHCPv4 (serveur DHCP — attention, un seul DHCP actif par réseau)"
  echo "  0. Ne préparer aucun service / quitter"
  read -r -p "Choix [0] : " choice
  case "${choice:-0}" in
    0) log "Aucun service sélectionné ; aucune modification effectuée."; exit 0 ;;
    1) SERVICES=adguardhome ;;
    2) SERVICES=pihole ;;
    3) SERVICES=technitium ;;
    4) SERVICES=unbound ;;
    5) SERVICES=nginx-proxy-manager ;;
    6) SERVICES=traefik ;;
    7) SERVICES=kea ;;
    *) die "Choix invalide." ;;
  esac
fi
[[ "$SERVICES" =~ ^(adguardhome|pihole|technitium|unbound|nginx-proxy-manager|traefik|kea)$ ]] || die "Choisir un service valide. Tous sont facultatifs ; utiliser le menu 0 pour ne rien préparer."
if [[ "$SERVICES" == kea ]]; then
  (( BIND_ADDRESS_ARGUMENT == 0 )) || die "Kea utilise --kea-interface et non --bind."
  BIND_ADDRESS=""
fi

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

if [[ "$SERVICES" != kea && -z "$BIND_ADDRESS" && $NON_INTERACTIVE -eq 0 && -t 0 ]]; then
  read -r -p "IPv4 LAN attribuée à cette VM (vide = toutes interfaces) : " BIND_ADDRESS
fi
if [[ "$SERVICES" != kea && -z "$BIND_ADDRESS" && $ALLOW_ALL_INTERFACES -eq 0 ]]; then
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
    if address.version != 4 or address.is_loopback or address.is_unspecified or address.is_multicast or not address.is_private:
        raise ValueError()
except ValueError:
    raise SystemExit("Adresse IPv4 LAN invalide : fournir une IPv4 privée attribuée à cette VM.")
PY
  ip -o -4 addr show | awk '{split($4,a,"/");print a[1]}' | grep -Fxq "$BIND_ADDRESS" || die "Cette IPv4 n'est pas attribuée à la VM."
fi

if [[ "$SERVICES" == kea ]]; then
  [[ -z "$BIND_ADDRESS" ]] || die "Kea utilise --kea-interface et non --bind ; ne pas fournir --bind avec Kea."
  [[ "$(uname -m)" == x86_64 ]] || die "L'image officielle ISC Kea 3.2.1 est publiée pour linux/amd64 uniquement."

  if [[ -z "$KEA_INTERFACE" && $NON_INTERACTIVE -eq 0 && -t 0 ]]; then read -r -p "Interface réseau LAN pour Kea (ex. ens18) : " KEA_INTERFACE; fi
  if [[ -z "$KEA_SUBNET" && $NON_INTERACTIVE -eq 0 && -t 0 ]]; then read -r -p "Sous-réseau IPv4 à desservir (CIDR) : " KEA_SUBNET; fi
  if [[ -z "$KEA_POOL" && $NON_INTERACTIVE -eq 0 && -t 0 ]]; then read -r -p "Plage DHCP (début-fin) : " KEA_POOL; fi
  if [[ -z "$KEA_ROUTER" && $NON_INTERACTIVE -eq 0 && -t 0 ]]; then read -r -p "Passerelle annoncée aux clients : " KEA_ROUTER; fi
  if [[ -z "$KEA_DNS" && $NON_INTERACTIVE -eq 0 && -t 0 ]]; then read -r -p "Serveurs DNS annoncés (IPv4 séparées par des virgules) : " KEA_DNS; fi
  [[ -n "$KEA_INTERFACE" && -n "$KEA_SUBNET" && -n "$KEA_POOL" && -n "$KEA_ROUTER" && -n "$KEA_DNS" ]] || die "Kea exige --kea-interface, --kea-subnet, --kea-pool, --kea-router et --kea-dns."
  [[ "$KEA_VALID_LIFETIME" =~ ^[0-9]+$ ]] || die "--kea-valid-lifetime doit être un nombre de secondes."
  command -v ip >/dev/null 2>&1 || die "iproute2 requis pour Kea."
  ip link show dev "$KEA_INTERFACE" >/dev/null 2>&1 || die "Interface réseau inconnue : $KEA_INTERFACE."
  ip -o link show dev "$KEA_INTERFACE" | grep -Eq '<[^>]*UP[,>]' || die "L'interface $KEA_INTERFACE doit être active (UP)."
  if (( CONFIRM_DHCP_AUTHORITY == 0 )); then
    if (( NON_INTERACTIVE )) || [[ ! -t 0 ]]; then
      die "Kea exige --confirm-dhcp-authority : désactiver d'abord le DHCP existant du réseau."
    fi
    echo "[ATTENTION] Kea deviendra un serveur DHCPv4 actif sur le réseau de cette interface."
    echo "[ATTENTION] Un seul serveur DHCP doit distribuer des baux sur ce segment."
    echo "[ATTENTION] L'adresse de la VM Kea doit rester stable et être exclue de la plage DHCP ; le profil ne modifie pas le réseau Debian."
    read -r -p "As-tu désactivé le DHCP de la box/routeur et de tout autre serveur ? Saisir OUI pour confirmer : " answer
    [[ "$answer" == OUI ]] || die "Préparation de Kea annulée."
    CONFIRM_DHCP_AUTHORITY=1
  fi
  mapfile -t kea_interface_cidrs < <(ip -o -4 addr show dev "$KEA_INTERFACE" | awk '{print $4}')
  (("${#kea_interface_cidrs[@]}" > 0)) || die "Aucune adresse IPv4 n'est configurée sur $KEA_INTERFACE."
  KEA_INTERFACE_ADDRESS="$(python3 - "$KEA_SUBNET" "${kea_interface_cidrs[@]}" <<'PY'
import ipaddress,sys
try:
    network=ipaddress.ip_network(sys.argv[1], strict=True)
    matches=[str(ipaddress.ip_interface(item).ip) for item in sys.argv[2:] if ipaddress.ip_interface(item).ip in network]
except ValueError as exc:
    raise SystemExit(f"Sous-réseau ou adresse d'interface invalide : {exc}")
if len(matches) != 1:
    raise SystemExit("L'interface doit avoir exactement une IPv4 dans le sous-réseau DHCP choisi.")
print(matches[0])
PY
  )" || die "Impossible de déterminer l'adresse IPv4 de Kea sur le sous-réseau."
fi

if (( DRY_RUN )); then
  log "DRY-RUN : service=$SERVICES ; données=$DATA_DIR ; liaison=${BIND_ADDRESS:-interface dédiée ou toutes interfaces}"
  if [[ "$SERVICES" == kea ]]; then
    log "DRY-RUN Kea : interface=$KEA_INTERFACE ; IP=$KEA_INTERFACE_ADDRESS ; subnet=$KEA_SUBNET ; pool=$KEA_POOL ; router=$KEA_ROUTER ; DNS=$KEA_DNS ; durée=$KEA_VALID_LIFETIME ; autorité DHCP confirmée=$CONFIRM_DHCP_AUTHORITY"
  fi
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
  bash "$STANDARDS_SCRIPT" --profile-bootstrap
  [[ -f "$STANDARDS_MARKER" ]] || die "Standards n'a pas confirmé sa réussite."
else
  log "Socle Standards déjà présent : aucune nouvelle exécution."
fi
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
  nginx-proxy-manager) ports=(80 81 443) ;;
  traefik) ports=(80 443) ;;
  kea) ports=(67) ;;
esac
# Empêcher la préparation de deux solutions concurrentes qui réclament les mêmes ports.
case "$SERVICES" in
  adguardhome|pihole|technitium)
    for alternative in adguardhome pihole technitium; do
      [[ "$alternative" == "$SERVICES" ]] && continue
      [[ ! -f "$DATA_DIR/stacks/$alternative/compose.yaml" ]] || die "Un DNS principal ($alternative) est déjà préparé. Un seul DNS principal est autorisé par VM."
    done
    if [[ "$SERVICES" == adguardhome || "$SERVICES" == pihole ]]; then
      for proxy in nginx-proxy-manager traefik; do
        [[ ! -f "$DATA_DIR/stacks/$proxy/compose.yaml" ]] || die "Le DNS choisi utilise déjà le port 80. Le reverse proxy $proxy est préparé sur ce port ; utilisez une autre VM."
      done
    fi ;;
  nginx-proxy-manager|traefik)
    for alternative in nginx-proxy-manager traefik; do
      [[ "$alternative" == "$SERVICES" ]] && continue
      [[ ! -f "$DATA_DIR/stacks/$alternative/compose.yaml" ]] || die "Un reverse proxy ($alternative) est déjà préparé. Choisir Nginx Proxy Manager OU Traefik."
    done
    for dns in adguardhome pihole; do
      [[ ! -f "$DATA_DIR/stacks/$dns/compose.yaml" ]] || die "Le reverse proxy utilise le port 80, déjà réservé par le DNS $dns. Utilisez une autre VM."
    done ;;
esac
if [[ "$SERVICES" == kea ]] && command -v pgrep >/dev/null 2>&1; then
  for daemon in kea-dhcp4 dhcpd; do
    if pgrep -x "$daemon" >/dev/null 2>&1; then
      die "Un serveur DHCP local ($daemon) est déjà actif ; arrêter et vérifier ce service avant de continuer."
    fi
  done
  if pgrep -x dnsmasq >/dev/null 2>&1; then
    log "[ATTENTION] dnsmasq est actif sur l'hôte ; vérifier sa configuration DHCP avant de confirmer l'autorité Kea."
  fi
fi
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

[[ ! -L "$DATA_DIR/.env" ]] || die "Le fichier .env ne doit pas être un lien symbolique."
if [[ -f "$DATA_DIR/.env" && $FORCE_CONFIG -eq 0 ]]; then
  existing_data="$(sed -n 's/^DATA_DIR=//p' "$DATA_DIR/.env" | head -n 1)"
  existing_bind="$(sed -n 's/^BIND_ADDRESS=//p' "$DATA_DIR/.env" | head -n 1)"
  [[ "$existing_data" == "$DATA_DIR" && ( "$SERVICES" == kea || "$existing_bind" == "$BIND_ADDRESS" ) ]] || die "Le .env existant contient d'autres paramètres. Sauvegarder puis relancer avec --force-config."
  if [[ "$SERVICES" == pihole ]] && ! grep -q '^PIHOLE_WEBPASSWORD=..*' "$DATA_DIR/.env"; then
    die "Le secret Pi-hole manque dans le .env existant. Sauvegarder puis utiliser --force-config."
  fi
else
  old_password=""
  old_bind="$BIND_ADDRESS"
  if [[ -f "$DATA_DIR/.env" ]]; then
    cp -a "$DATA_DIR/.env" "$DATA_DIR/.env.backup.$(date +%Y%m%d%H%M%S%N)"
    old_password="$(sed -n 's/^PIHOLE_WEBPASSWORD=//p' "$DATA_DIR/.env" | head -n 1)"
    if [[ "$SERVICES" == kea ]]; then old_bind="$(sed -n 's/^BIND_ADDRESS=//p' "$DATA_DIR/.env" | head -n 1)"; fi
  fi
  env_tmp="$DATA_DIR/.env.tmp.$$"
  {
    printf 'DATA_DIR=%s\n' "$DATA_DIR"
    printf 'BIND_ADDRESS=%s\n' "$old_bind"
    if [[ "$SERVICES" == pihole && -z "$old_password" ]]; then
      command -v openssl >/dev/null || die "openssl requis pour générer le secret Pi-hole."
      old_password="$(openssl rand -hex 24)"
    fi
    # Préserver le secret Pi-hole même lorsqu'un autre service est préparé ensuite.
    if [[ -n "$old_password" ]]; then
      printf 'PIHOLE_WEBPASSWORD=%s\n' "$old_password"
    fi
  } > "$env_tmp"
  chmod 0600 "$env_tmp"
  mv "$env_tmp" "$DATA_DIR/.env"
fi

required_dirs=("$DATA_DIR/stacks/$SERVICES")
case "$SERVICES" in
  adguardhome) required_dirs+=("$DATA_DIR/adguardhome/work" "$DATA_DIR/adguardhome/conf") ;;
  pihole) required_dirs+=("$DATA_DIR/pihole/etc-pihole" "$DATA_DIR/pihole/etc-dnsmasq.d") ;;
  technitium) required_dirs+=("$DATA_DIR/technitium/config") ;;
  unbound) required_dirs+=("$DATA_DIR/unbound/conf" "$DATA_DIR/unbound/state") ;;
  nginx-proxy-manager) required_dirs+=("$DATA_DIR/nginx-proxy-manager/data" "$DATA_DIR/nginx-proxy-manager/letsencrypt") ;;
  traefik) required_dirs+=("$DATA_DIR/traefik/dynamic") ;;
  kea) required_dirs+=("$DATA_DIR/kea/conf" "$DATA_DIR/kea/leases") ;;
esac
missing_dirs=()
for directory in "${required_dirs[@]}"; do
  [[ ! -L "$directory" ]] || die "Lien symbolique refusé pour le dossier de service : $directory"
  [[ -d "$directory" ]] || missing_dirs+=("$directory")
done
if (("${#missing_dirs[@]}" > 0)) && (( CONFIRM_CREATE_DATA_DIRS == 0 )); then
  printf '[INFO] Répertoires à créer :\n'
  printf '  - %s\n' "${missing_dirs[@]}"
  if (( NON_INTERACTIVE )) || [[ ! -t 0 ]]; then
    die "Ajouter --confirm-create-data-dirs après vérification des répertoires."
  fi
  read -r -p "Créer ces répertoires sans toucher aux données existantes ? [o/N] " answer
  [[ "${answer,,}" == o || "${answer,,}" == oui ]] || die "Création des répertoires annulée."
fi
for directory in "${required_dirs[@]}"; do
  if [[ "$SERVICES" == unbound && ( "$directory" == "$DATA_DIR/unbound/conf" || "$directory" == "$DATA_DIR/unbound/state" ) ]]; then
    install -d -o 1000 -g 1000 -m 0750 "$directory"
  else
    install -d -m 0750 "$directory"
  fi
done
[[ ! -L "$DATA_DIR/traefik/dynamic/empty.yaml" ]] || die "Le fichier Traefik empty.yaml ne doit pas être un lien symbolique."
if [[ "$SERVICES" == traefik && ! -e "$DATA_DIR/traefik/dynamic/empty.yaml" ]]; then
  install -m 0640 "$SCRIPT_DIR/stacks/traefik/dynamic/empty.yaml" "$DATA_DIR/traefik/dynamic/empty.yaml"
fi
if [[ "$SERVICES" == unbound ]]; then
  unbound_conf_source="$SCRIPT_DIR/stacks/unbound/unbound.conf"
  unbound_conf_target="$DATA_DIR/unbound/conf/unbound.conf"
  [[ ! -L "$unbound_conf_target" ]] || die "unbound.conf ne doit pas être un lien symbolique."
  [[ -r "$unbound_conf_source" ]] || die "Configuration Unbound modèle absente."
  docker_bridge_cidr="$(docker network inspect bridge --format '{{(index .IPAM.Config 0).Subnet}}' 2>/dev/null || true)"
  [[ -n "$docker_bridge_cidr" ]] || die "Impossible de détecter le sous-réseau du bridge Docker."
  lan_interface_cidr=""
  if [[ -n "$BIND_ADDRESS" ]]; then
    lan_interface_cidr="$(ip -o -4 addr show | awk -v target="$BIND_ADDRESS" '{split($4,a,"/"); if (a[1] == target) {print $4; exit}}')"
    [[ -n "$lan_interface_cidr" ]] || die "Impossible de détecter le préfixe réseau de BIND_ADDRESS."
  fi
  unbound_conf_tmp="$unbound_conf_target.tmp.$$"
  python3 "$SCRIPT_DIR/render_unbound_config.py" \
    --template "$unbound_conf_source" \
    --output "$unbound_conf_tmp" \
    --docker-cidr "$docker_bridge_cidr" \
    --lan-interface-cidr "$lan_interface_cidr"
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
  unbound_key="$DATA_DIR/unbound/state/root.key"
  if [[ -L "$unbound_key" ]]; then
    die "root.key ne doit pas être un lien symbolique."
  elif [[ ! -e "$unbound_key" || ! -s "$unbound_key" ]]; then
    install -o 1000 -g 1000 -m 0640 "$SCRIPT_DIR/stacks/unbound/root.key" "$unbound_key"
  elif [[ ! -f "$unbound_key" || "$(stat -c '%u' "$unbound_key")" != 1000 ]]; then
    die "root.key doit être un fichier normal possédé par l'UID 1000 du conteneur Unbound."
  else
    grep -Eq '^\.[[:space:]]+IN[[:space:]]+(DS|DNSKEY)[[:space:]]' "$unbound_key" || die "root.key existant ne contient pas d'ancre DNS racine reconnue."
    current_anchor="$(grep -E '^\.[[:space:]]+IN[[:space:]]+DS[[:space:]]+38696[[:space:]]' "$SCRIPT_DIR/stacks/unbound/root.key" || true)"
    [[ -n "$current_anchor" ]] || die "Ancre DNSSEC KSK-2024 absente du modèle."
    if grep -Eq '^\.[[:space:]]+IN[[:space:]]+DS[[:space:]]+38696[[:space:]]' "$unbound_key"; then
      grep -Fqx "$current_anchor" "$unbound_key" || die "L'ancre KSK-2024 présente dans root.key ne correspond pas à la valeur IANA attendue."
    else
      printf '\n%s\n' "$current_anchor" >> "$unbound_key"
      log "Ancre DNSSEC KSK-2024 ajoutée au root.key existant."
    fi
    key_mode="$(stat -c '%a' "$unbound_key")"
    (( (8#$key_mode & 007) == 0 )) || die "root.key est trop accessible ; retirer les droits aux autres utilisateurs."
    chmod 0640 "$unbound_key"
  fi
fi
if [[ "$SERVICES" == kea ]]; then
  kea_conf_source="$DATA_DIR/kea/conf/kea-dhcp4.conf"
  [[ ! -L "$kea_conf_source" ]] || die "Le fichier de configuration Kea ne doit pas être un lien symbolique."
  kea_conf_tmp="$kea_conf_source.tmp.$RANDOM"
  python3 "$SCRIPT_DIR/render_kea_config.py" \
    --interface "$KEA_INTERFACE" \
    --interface-address "$KEA_INTERFACE_ADDRESS" \
    --subnet "$KEA_SUBNET" \
    --pool "$KEA_POOL" \
    --router "$KEA_ROUTER" \
    --dns "$KEA_DNS" \
    --valid-lifetime "$KEA_VALID_LIFETIME" \
    --output "$kea_conf_tmp"
  chmod 0640 "$kea_conf_tmp"
  if [[ -e "$kea_conf_source" ]]; then
    if cmp -s "$kea_conf_tmp" "$kea_conf_source"; then
      rm -f "$kea_conf_tmp"
      log "Configuration Kea existante identique : réutilisation."
    elif (( FORCE_CONFIG )); then
      cp -a "$kea_conf_source" "$kea_conf_source.backup.$(date +%Y%m%d%H%M%S)"
      mv "$kea_conf_tmp" "$kea_conf_source"
    else
      rm -f "$kea_conf_tmp"
      die "Configuration Kea existante différente. Sauvegarder puis utiliser --force-config."
    fi
  else
    mv "$kea_conf_tmp" "$kea_conf_source"
  fi
fi

source_file="$SCRIPT_DIR/stacks/$SERVICES/compose.yaml"
[[ -r "$source_file" ]] || die "Compose modèle absent : $source_file"
target="$DATA_DIR/stacks/$SERVICES/compose.yaml"
[[ ! -L "$target" ]] || die "Compose cible est un lien symbolique : $target"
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
if [[ "$MODE" == prepare ]]; then
  log "Préparation terminée. Aucun conteneur applicatif n'a été démarré et aucun service réseau de l'hôte n'a été modifié."
  log "Dossier prêt à exporter : $bundle"
else
  import_args=(--directory "$bundle" --url "$PORTAINER_URL" --endpoint-id "$ENDPOINT_ID")
  [[ -z "$API_KEY_FILE" ]] || import_args+=(--api-key-file "$API_KEY_FILE")
  [[ -z "$CA_CERT" ]] || import_args+=(--ca-cert "$CA_CERT")
  (( CONFIRM_IMPORT )) && import_args+=(--yes)
  (( CONFIRM_DHCP_AUTHORITY )) && import_args+=(--confirm-dhcp-authority)
  python3 "$COMMON_DIR/portainer-import.py" "${import_args[@]}"
  log "Import direct terminé via le moteur commun Portainer."
fi
if [[ "$MODE" == prepare && -t 0 && $NON_INTERACTIVE -eq 0 ]]; then
  read -r -p "Préparer un autre service facultatif compatible ? [o/N] " answer
  if [[ "${answer,,}" == o || "${answer,,}" == oui ]]; then
    next_args=(--data-dir "$DATA_DIR")
    if [[ -n "$BIND_ADDRESS" ]]; then
      next_args+=(--bind "$BIND_ADDRESS")
    else
      next_args+=(--allow-all-interfaces)
    fi
    exec bash "$SCRIPT_DIR/install.sh" "${next_args[@]}"
  fi
fi
