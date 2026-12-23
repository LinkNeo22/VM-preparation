#!/usr/bin/env bash
set -Eeuo pipefail
VERSION="0.1.0"
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PROFILE_STATE_DIR="/etc/vm-preparation/profiles/reseau"
CONFIG_FILE="$PROFILE_STATE_DIR/config.env"
DATA_DIR=""
BIND_ADDRESS=""
SERVICES=""
MODE="prepare"
NON_INTERACTIVE=0
DRY_RUN=0
FORCE_CONFIG=0
CONFIRM_STANDARDS=0
ALLOW_ALL_INTERFACES=0
CONFIRM_CREATE_DATA_DIRS=0
if [[ -r "$CONFIG_FILE" ]]; then
 # shellcheck disable=SC1090
 source "$CONFIG_FILE"
fi
usage() {
cat <<'EOF'
Profil Réseau — DNS local (AdGuard Home, Pi-hole ou Technitium).
Usage: sudo bash install.sh --services SERVICE --data-dir PATH [options]
  --services SERVICE       adguardhome, pihole ou technitium (un seul choix)
  --data-dir PATH          Racine persistante des configurations (à choisir)
  --bind IPv4               IPv4 LAN de cette VM (recommandé)
  --allow-all-interfaces    Confirmer l'écoute sur toutes les interfaces
  --confirm-standards       Autoriser l'exécution automatique de Standards en non interactif
  --confirm-create-data-dirs Autoriser la création des répertoires de données
  --force-config            Sauvegarder puis remplacer les Compose locaux générés
  --dry-run                 Simuler sans modifier le système
  --non-interactive         Interdire les questions interactives
  --help --version
Les trois serveurs DNS sont mutuellement exclusifs : ils utilisent tous le port 53.
Le DHCP et le reverse proxy ne sont pas activés par cette première version.
EOF
}
die(){ echo "[ERREUR] $*" >&2; exit 1; }
log(){ echo "[INFO] $*"; }
while (($#)); do
 case "$1" in
  --services) (($#>=2)) || die "Valeur manquante"; SERVICES="$2"; shift 2 ;;
  --data-dir) (($#>=2)) || die "Valeur manquante"; DATA_DIR="$2"; shift 2 ;;
  --bind) (($#>=2)) || die "Valeur manquante"; BIND_ADDRESS="$2"; shift 2 ;;
  --mode) (($#>=2)) || die "Valeur manquante"; MODE="$2"; shift 2 ;;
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
[[ "$MODE" == prepare ]] || die "Seul le mode prepare est disponible dans cette première version ; utiliser l’import différé commun."
[[ "$SERVICES" =~ ^(adguardhome|pihole|technitium)$ ]] || die "Choisir exactement un service : adguardhome, pihole ou technitium."
if [[ -z "$SERVICES" && $NON_INTERACTIVE -eq 0 && -t 0 ]]; then
 echo "Choisir un serveur DNS principal :"
 echo "  1. AdGuard Home"
 echo "  2. Pi-hole"
 echo "  3. Technitium DNS"
 read -r -p "Choix [1-3] : " choice
 case "${choice:-1}" in 1) SERVICES=adguardhome ;; 2) SERVICES=pihole ;; 3) SERVICES=technitium ;; *) die "Choix invalide." ;; esac
fi
if [[ -z "$DATA_DIR" && $NON_INTERACTIVE -eq 0 && -t 0 ]]; then
 read -r -p "Racine persistante des configurations réseau (chemin absolu) : " DATA_DIR
fi
[[ "$DATA_DIR" = /* ]] || die "--data-dir est obligatoire et doit être absolu."
[[ -d "$(dirname "$DATA_DIR")" ]] || die "Le parent de DATA_DIR doit déjà exister."
if [[ -z "$BIND_ADDRESS" && $NON_INTERACTIVE -eq 0 && -t 0 ]]; then
 read -r -p "IPv4 LAN attribuée à cette VM (vide = toutes interfaces) : " BIND_ADDRESS
fi
if [[ -z "$BIND_ADDRESS" && $ALLOW_ALL_INTERFACES -eq 0 ]]; then
 if [[ $NON_INTERACTIVE -eq 1 || ! -t 0 ]]; then die "Fournir --bind ou confirmer --allow-all-interfaces."; fi
 read -r -p "ATTENTION : exposition sur toutes les interfaces. Confirmer ? [o/N] " answer
 [[ "${answer,,}" == o || "${answer,,}" == oui ]] || die "Installation annulée."
 ALLOW_ALL_INTERFACES=1
fi
if [[ -n "$BIND_ADDRESS" ]]; then
 command -v ip >/dev/null 2>&1 || die "iproute2 requis."
 python3 - "$BIND_ADDRESS" <<'PY'
import ipaddress,sys
try:
 a=ipaddress.ip_address(sys.argv[1])
 assert a.version==4 and not (a.is_loopback or a.is_unspecified or a.is_multicast)
except Exception: raise SystemExit("Adresse IPv4 LAN invalide.")
PY
 ip -o -4 addr show | awk '{split($4,a,"/");print a[1]}' | grep -Fxq "$BIND_ADDRESS" || die "Cette IPv4 n'est pas attribuée à la VM."
fi
if (( DRY_RUN )); then
 log "DRY-RUN : profil=reseau, service=$SERVICES, données=$DATA_DIR, bind=${BIND_ADDRESS:-toutes interfaces}, mode=$MODE"
 exit 0
fi
[[ $EUID -eq 0 ]] || die "Exécuter avec sudo."
install -d -m 0700 "$PROFILE_STATE_DIR"
LOG_FILE=/var/log/profile-reseau.log
touch "$LOG_FILE"; chmod 0600 "$LOG_FILE"
exec > >(tee -a "$LOG_FILE") 2>&1
exec 9>/run/lock/profile-reseau.lock
flock -n 9 || die "Une installation Réseau est déjà en cours."
STANDARDS_SCRIPT="$SCRIPT_DIR/../standards/prepare-vm-debian.sh"
STANDARDS_MARKER=/etc/prepare-vm-debian/standards-completed
[[ -r "$STANDARDS_SCRIPT" ]] || die "Script Standards absent."
if [[ ! -f "$STANDARDS_MARKER" ]]; then
 if (( CONFIRM_STANDARDS == 0 )); then
  if (( NON_INTERACTIVE )) || [[ ! -t 0 ]]; then die "Ajouter --confirm-standards pour autoriser le socle commun en mode non interactif."; fi
  read -r -p "Le socle Standards va préparer Debian et Docker si nécessaire. Continuer ? [o/N] " answer
  [[ "${answer,,}" == o || "${answer,,}" == oui ]] || die "Annulé."
 fi
fi
bash "$STANDARDS_SCRIPT" --profile-bootstrap
[[ -f "$STANDARDS_MARKER" ]] || die "Standards n'a pas confirmé sa réussite."
source /etc/os-release
[[ "$ID" == debian && ( "$VERSION_ID" == 12 || "$VERSION_ID" == 13 ) ]] || die "Debian 12 ou 13 requis."
command -v docker >/dev/null && docker info >/dev/null 2>&1 || die "Docker doit être installé et actif."
docker compose version >/dev/null 2>&1 || die "Docker Compose V2 requis."
for c in python3 ss ip; do command -v "$c" >/dev/null || die "Commande requise absente : $c"; done
if ss -H -lntu | awk '{print $5}' | grep -Eq '(^|:|])53$'; then
 die "Le port DNS 53 est déjà occupé sur l'hôte. Identifier le service (systemd-resolved, dnsmasq, autre) avant de poursuivre ; aucune désactivation automatique."
fi
if [[ -e "$DATA_DIR" && ! -d "$DATA_DIR" ]]; then die "DATA_DIR existe mais n'est pas un dossier."; fi
if [[ ! -d "$DATA_DIR" ]]; then
 if (( CONFIRM_CREATE_DATA_DIRS == 0 )); then
  if (( NON_INTERACTIVE )) || [[ ! -t 0 ]]; then die "Le dossier DATA_DIR manque. Ajouter --confirm-create-data-dirs après vérification."; fi
  read -r -p "Créer $DATA_DIR ? [o/N] " answer
  [[ "${answer,,}" == o || "${answer,,}" == oui ]] || die "Création annulée."
 fi
 install -d -m 0750 "$DATA_DIR"
fi
# Un DNS par VM dans cette première version. Les volumes existants ne sont jamais effacés.
install -d -m 0750 "$DATA_DIR/stacks"
if [[ -e "$DATA_DIR/.env" && $FORCE_CONFIG -eq 0 ]]; then
 die "Un .env existe déjà. Conserver-le et utiliser --force-config seulement après sauvegarde."
fi
if [[ -e "$DATA_DIR/.env" && $FORCE_CONFIG -eq 1 ]]; then
 cp -a "$DATA_DIR/.env" "$DATA_DIR/.env.backup.$(date +%Y%m%d%H%M%S)"
fi
case "$SERVICES" in
 adguardhome) ports="53/tcp,53/udp,3000/tcp" ;;
 pihole) ports="53/tcp,53/udp,80/tcp" ;;
 technitium) ports="53/tcp,53/udp,5380/tcp,53443/tcp" ;;
esac
for p in ${ports//,/ }; do
 port="${p%/*}"
 if ss -H -lntu | awk '{print $5}' | grep -Eq "(^|:|\])$port$"; then die "Port $port déjà utilisé. Aucun service existant n'a été arrêté."; fi
done
export DATA_DIR BIND_ADDRESS
env_tmp="$DATA_DIR/.env.tmp.$$"
{
 printf 'DATA_DIR=%s\n' "$DATA_DIR"
 printf 'BIND_ADDRESS=%s\n' "$BIND_ADDRESS"
 case "$SERVICES" in
  pihole)
   command -v openssl >/dev/null || die "openssl requis pour générer le secret Pi-hole."
   printf 'PIHOLE_WEBPASSWORD=%s\n' "$(openssl rand -hex 24)"
   ;;
 esac
} > "$env_tmp"
chmod 0600 "$env_tmp"
mv "$env_tmp" "$DATA_DIR/.env"
mkdir -p "$DATA_DIR/stacks/$SERVICES"
source_file="$SCRIPT_DIR/stacks/$SERVICES/compose.yaml"
[[ -r "$source_file" ]] || die "Compose modèle absent : $source_file"
target="$DATA_DIR/stacks/$SERVICES/compose.yaml"
if [[ -e "$target" && $FORCE_CONFIG -eq 0 ]]; then die "Compose existant : $target. Utiliser --force-config après sauvegarde."; fi
if [[ -e "$target" && $FORCE_CONFIG -eq 1 ]]; then cp -a "$target" "$target.backup.$(date +%Y%m%d%H%M%S)"; fi
cp "$source_file" "$target"
chmod 0640 "$target"
docker compose --env-file "$DATA_DIR/.env" -f "$target" config --quiet || die "Compose invalide."
install -m 0600 /dev/null "$CONFIG_FILE.tmp"
{
 printf 'DATA_DIR=%q\n' "$DATA_DIR"
 printf 'BIND_ADDRESS=%q\n' "$BIND_ADDRESS"
 printf 'SERVICES=%q\n' "$SERVICES"
} > "$CONFIG_FILE.tmp"
mv "$CONFIG_FILE.tmp" "$CONFIG_FILE"
chmod 0600 "$CONFIG_FILE"
COMMON_DIR="$SCRIPT_DIR/../common"
prepare_output="$(python3 "$COMMON_DIR/deployment.py" prepare --data-dir "$DATA_DIR" --profile reseau --services "$SERVICES")"
printf '%s\n' "$prepare_output"
bundle="$(sed -n 's/^\[OK\] Déploiement préparé : //p' <<< "$prepare_output" | tail -n 1)"
[[ -d "$bundle" ]] || die "Dossier de déploiement introuvable."
python3 "$COMMON_DIR/verify-target.py" --directory "$bundle"
if [[ "$MODE" == direct ]]; then
 die "Le mode direct nécessite les paramètres Portainer ; utiliser l'import différé via profiles/common/portainer-import.py pour cette première version."
fi
log "Préparation terminée. Aucun conteneur DNS n'a été démarré et aucun résolveur système n'a été modifié."
log "Dossier prêt à exporter : $bundle"
