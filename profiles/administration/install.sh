#!/usr/bin/env bash
set -Eeuo pipefail
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd -- "$SCRIPT_DIR/.." && pwd)"
COMMON_DIR="$ROOT_DIR/common"
STATE_DIR="/etc/vm-preparation/profiles/administration"
DATA_DIR=""
BIND_ADDRESS=""
SERVICES="portainer"
MODE="prepare"
CONFIRM_STANDARDS=0
NON_INTERACTIVE=0
BOOTSTRAP_PORTAINER=0
FORCE_CONFIG=0
ALLOW_ALL_INTERFACES=0
PORTAINER_EXPECT_RUNNING=0
die(){ echo "[ERREUR] $*" >&2; exit 1; }
usage(){
cat <<'EOF'
Profil Administration — préparation d'une VM centrale.
Usage: sudo bash install.sh [options]
  --data-dir PATH          Racine persistante à choisir
  --bind IPv4              Adresse IPv4 LAN d'écoute
  --services LIST          portainer,uptime-kuma,beszel-hub,dozzle,netbox (défaut : portainer)
  --mode MODE              prepare (défaut) ou direct (import immédiat via Portainer)
  --bootstrap-portainer    Installer/démarrer explicitement Portainer CE local
  --confirm-standards      Autoriser Standards en mode non interactif
  --non-interactive        Interdire les questions
  --force-config           Sauvegarder les fichiers générés avant remplacement
  --allow-all-interfaces   Confirmer l'écoute sur toutes les interfaces
  --help
Le mode normal prépare les Compose sans démarrer les applications.
EOF
}
while (($#)); do
  case "$1" in
    --data-dir) (($# >= 2)) || die "Valeur manquante"; DATA_DIR="$2"; shift 2;;
    --bind) (($# >= 2)) || die "Valeur manquante"; BIND_ADDRESS="$2"; shift 2;;
    --services) (($# >= 2)) || die "Valeur manquante"; SERVICES="$2"; shift 2;;
    --mode) (($# >= 2)) || die "Valeur manquante"; MODE="$2"; shift 2;;
    --confirm-standards) CONFIRM_STANDARDS=1; shift;;
    --non-interactive) NON_INTERACTIVE=1; shift;;
    --bootstrap-portainer) BOOTSTRAP_PORTAINER=1; shift;;
    --force-config) FORCE_CONFIG=1; shift;;
    --allow-all-interfaces) ALLOW_ALL_INTERFACES=1; shift;;
    -h|--help) usage; exit 0;;
    *) die "Option inconnue : $1";;
  esac
done
if [[ -r "$STATE_DIR/config.env" ]]; then
  # Les anciennes versions de config.env ne contiennent pas encore ces clés.
  # Avec set -e, grep sans correspondance doit rester un cas normal.
  previous_portainer_state="$(grep "^PORTAINER_EXPECT_RUNNING=" "$STATE_DIR/config.env" | cut -d= -f2- | tail -n1 || true)"
  previous_bootstrap_state="$(grep "^BOOTSTRAP_PORTAINER=" "$STATE_DIR/config.env" | cut -d= -f2- | tail -n1 || true)"
  if [[ "$previous_portainer_state" == "1" || "$previous_bootstrap_state" == "1" ]]; then PORTAINER_EXPECT_RUNNING=1; fi
fi
(( BOOTSTRAP_PORTAINER )) && PORTAINER_EXPECT_RUNNING=1
if [[ ! -f /etc/prepare-vm-debian/standards-completed ]]; then
  if (( NON_INTERACTIVE )); then (( CONFIRM_STANDARDS )) || die "Standards absent : ajouter --confirm-standards."
  elif [[ -t 0 ]]; then
    read -r -p "Exécuter Standards avant Administration ? [o/N] " answer
    [[ "${answer,,}" == "o" || "${answer,,}" == "oui" ]] || die "Standards est obligatoire."
  else die "Standards absent ; confirmer explicitement son exécution."; fi
  bash "$ROOT_DIR/standards/prepare-vm-debian.sh" --profile-bootstrap
fi
command -v docker >/dev/null 2>&1 || die "Docker est requis."
docker info >/dev/null 2>&1 || die "Daemon Docker indisponible."
docker compose version >/dev/null 2>&1 || die "Plugin Docker Compose absent."
if [[ -z "$DATA_DIR" && $NON_INTERACTIVE -eq 0 && -t 0 ]]; then
  read -r -p "Racine absolue des données persistantes : " DATA_DIR
fi
[[ "$DATA_DIR" == /* ]] || die "--data-dir absolu obligatoire."
[[ -d "$(dirname "$DATA_DIR")" ]] || die "Le parent de DATA_DIR doit déjà exister."
if [[ -z "$BIND_ADDRESS" && $NON_INTERACTIVE -eq 0 && -t 0 ]]; then
  read -r -p "IPv4 LAN configurée sur cette VM : " BIND_ADDRESS
fi
if [[ -n "$BIND_ADDRESS" ]]; then
  python3 - "$BIND_ADDRESS" <<'PY'
import ipaddress,sys
try:
    ip=ipaddress.ip_address(sys.argv[1])
    assert ip.version == 4 and not ip.is_loopback and not ip.is_unspecified and not ip.is_multicast
except Exception:
    raise SystemExit("Adresse IPv4 invalide.")
PY
  ip -o -4 addr show | awk '{print $4}' | cut -d/ -f1 | grep -Fxq "$BIND_ADDRESS" || die "Cette IPv4 n'est pas configurée sur la VM."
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
[[ "$MODE" == "prepare" || "$MODE" == "direct" ]] || die "--mode doit être prepare ou direct."
if [[ "$MODE" == "direct" ]] && (( NON_INTERACTIVE )); then die "Le mode direct requiert une session interactive pour saisir l’URL, le jeton et l’endpoint Portainer ; utiliser prepare pour l’automatisation."; fi
if (( BOOTSTRAP_PORTAINER )) && [[ "$MODE" != "prepare" ]]; then die "Le bootstrap Portainer et l’import direct doivent être exécutés en deux étapes : initialiser Portainer, puis relancer en --mode direct."; fi
IFS=',' read -r -a selected <<< "$SERVICES"
declare -A seen=()
for service in "${selected[@]}"; do
  case "$service" in portainer|uptime-kuma|beszel-hub|dozzle|netbox) ;; *) die "Service inconnu : $service";; esac
  [[ -z "${seen[$service]:-}" ]] || die "Service dupliqué : $service"
  seen[$service]=1
done
(("${#selected[@]}" > 0)) || die "Sélection vide."
if [[ -e "$DATA_DIR" && -n "$(find "$DATA_DIR" -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null)" ]]; then
  (( FORCE_CONFIG )) || die "DATA_DIR non vide ; vérifier les données et utiliser --force-config pour sauvegarder les configurations."
  backup="${DATA_DIR}.config-backup-$(date -u +%Y%m%dT%H%M%SZ)"
  install -d -m 0700 "$backup"
  [[ ! -f "$DATA_DIR/.env" ]] || cp -a "$DATA_DIR/.env" "$backup/"
  [[ ! -d "$DATA_DIR/stacks" ]] || cp -a "$DATA_DIR/stacks" "$backup/"
  echo "[INFO] Sauvegarde des configurations : $backup"
fi
install -d -m 0750 "$DATA_DIR" "$DATA_DIR/stacks"
for service in "${selected[@]}"; do
  case "$service" in
    portainer) install -d -m 0750 "$DATA_DIR/portainer";;
    netbox)
      install -d -m 0750 "$DATA_DIR/netbox/configuration" "$DATA_DIR/netbox/postgres" "$DATA_DIR/netbox/redis" "$DATA_DIR/netbox/redis-cache" "$DATA_DIR/netbox/media" "$DATA_DIR/netbox/reports" "$DATA_DIR/netbox/scripts"
      # NetBox s’exécute avec le groupe root dans le conteneur (netbox:root).
      # Le groupe root doit pouvoir écrire uniquement dans ces trois répertoires applicatifs.
      chown root:root "$DATA_DIR/netbox/media" "$DATA_DIR/netbox/reports" "$DATA_DIR/netbox/scripts"
      chmod 0770 "$DATA_DIR/netbox/media" "$DATA_DIR/netbox/reports" "$DATA_DIR/netbox/scripts"
      install -m 0640 "$SCRIPT_DIR/stacks/netbox/configuration.py" "$DATA_DIR/netbox/configuration/configuration.py"
      ;;
    uptime-kuma) install -d -m 0750 "$DATA_DIR/uptime-kuma";;
    beszel-hub) install -d -m 0750 "$DATA_DIR/beszel" "$DATA_DIR/beszel_socket";;
  esac
  install -d -m 0750 "$DATA_DIR/stacks/$service"
  cp "$SCRIPT_DIR/stacks/$service/compose.yaml" "$DATA_DIR/stacks/$service/compose.yaml"
done
OLD_NETBOX_DB_PASSWORD=""
OLD_NETBOX_REDIS_PASSWORD=""
OLD_NETBOX_REDIS_CACHE_PASSWORD=""
OLD_NETBOX_SECRET_KEY=""
OLD_NETBOX_API_TOKEN_PEPPER=""
OLD_NETBOX_ALLOWED_HOSTS=""
if [[ -f "$DATA_DIR/.env" ]]; then
  read_old_secret() { awk -F= -v key="$1" '$1 == key { print substr($0, index($0, "=") + 1); exit }' "$DATA_DIR/.env"; }
  OLD_NETBOX_DB_PASSWORD="$(read_old_secret NETBOX_DB_PASSWORD)"
  OLD_NETBOX_REDIS_PASSWORD="$(read_old_secret NETBOX_REDIS_PASSWORD)"
  OLD_NETBOX_REDIS_CACHE_PASSWORD="$(read_old_secret NETBOX_REDIS_CACHE_PASSWORD)"
  OLD_NETBOX_SECRET_KEY="$(read_old_secret NETBOX_SECRET_KEY)"
  OLD_NETBOX_API_TOKEN_PEPPER="$(read_old_secret NETBOX_API_TOKEN_PEPPER)"
  OLD_NETBOX_ALLOWED_HOSTS="$(read_old_secret NETBOX_ALLOWED_HOSTS)"
fi
if [[ -d "$DATA_DIR/netbox/postgres" && -n "$(find "$DATA_DIR/netbox/postgres" -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null)" && -z "$OLD_NETBOX_DB_PASSWORD" ]]; then
  die "Données PostgreSQL NetBox existantes mais NETBOX_DB_PASSWORD absent : refus de générer un nouveau secret et de perdre l’accès à la base. Restaurer le .env sauvegardé."
fi
umask 077
cat > "$DATA_DIR/.env" <<EOF
BIND_ADDRESS=$BIND_ADDRESS
PORTAINER_DATA_DIR=$DATA_DIR/portainer
UPTIME_KUMA_DATA_DIR=$DATA_DIR/uptime-kuma
BESZEL_DATA_DIR=$DATA_DIR/beszel
BESZEL_SOCKET_DIR=$DATA_DIR/beszel_socket
EOF
if [[ -n "${seen[netbox]:-}" || -n "$OLD_NETBOX_DB_PASSWORD" || -n "$OLD_NETBOX_REDIS_PASSWORD" || -n "$OLD_NETBOX_REDIS_CACHE_PASSWORD" || -n "$OLD_NETBOX_SECRET_KEY" || -n "$OLD_NETBOX_API_TOKEN_PEPPER" || -n "$OLD_NETBOX_ALLOWED_HOSTS" ]]; then
  netbox_secret() {
    local key="$1" previous
    case "$key" in
      NETBOX_DB_PASSWORD) previous="$OLD_NETBOX_DB_PASSWORD" ;;
      NETBOX_REDIS_PASSWORD) previous="$OLD_NETBOX_REDIS_PASSWORD" ;;
      NETBOX_REDIS_CACHE_PASSWORD) previous="$OLD_NETBOX_REDIS_CACHE_PASSWORD" ;;
      NETBOX_SECRET_KEY) previous="$OLD_NETBOX_SECRET_KEY" ;;
      NETBOX_API_TOKEN_PEPPER) previous="$OLD_NETBOX_API_TOKEN_PEPPER" ;;
      *) die "Secret NetBox inconnu : $key" ;;
    esac
    if [[ "$previous" =~ ^[a-f0-9]{96}$ ]]; then printf '%s\n' "$previous"; else python3 -c 'import secrets; print(secrets.token_hex(48))'; fi
  }
  {
    printf 'NETBOX_VERSION=%s\n' 'v4.7-5.1.2'
    printf 'NETBOX_CONFIG_DIR=%s\n' "$DATA_DIR/netbox/configuration"
    printf 'NETBOX_POSTGRES_DIR=%s\n' "$DATA_DIR/netbox/postgres"
    printf 'NETBOX_REDIS_DIR=%s\n' "$DATA_DIR/netbox/redis"
    printf 'NETBOX_REDIS_CACHE_DIR=%s\n' "$DATA_DIR/netbox/redis-cache"
    printf 'NETBOX_MEDIA_DIR=%s\n' "$DATA_DIR/netbox/media"
    printf 'NETBOX_REPORTS_DIR=%s\n' "$DATA_DIR/netbox/reports"
    printf 'NETBOX_SCRIPTS_DIR=%s\n' "$DATA_DIR/netbox/scripts"
    printf 'NETBOX_BIND_ADDRESS=%s\n' "$BIND_ADDRESS"
    if [[ -n "$OLD_NETBOX_ALLOWED_HOSTS" ]]; then printf 'NETBOX_ALLOWED_HOSTS=%s\n' "$OLD_NETBOX_ALLOWED_HOSTS"; elif [[ "$BIND_ADDRESS" == "0.0.0.0" ]]; then printf 'NETBOX_ALLOWED_HOSTS=*\n'; else printf 'NETBOX_ALLOWED_HOSTS=%s\n' "$BIND_ADDRESS"; fi
    printf 'NETBOX_DB_PASSWORD=%s\n' "$(netbox_secret NETBOX_DB_PASSWORD)"
    printf 'NETBOX_REDIS_PASSWORD=%s\n' "$(netbox_secret NETBOX_REDIS_PASSWORD)"
    printf 'NETBOX_REDIS_CACHE_PASSWORD=%s\n' "$(netbox_secret NETBOX_REDIS_CACHE_PASSWORD)"
    printf 'NETBOX_SECRET_KEY=%s\n' "$(netbox_secret NETBOX_SECRET_KEY)"
    printf 'NETBOX_API_TOKEN_PEPPER=%s\n' "$(netbox_secret NETBOX_API_TOKEN_PEPPER)"
  } >> "$DATA_DIR/.env"
fi
chmod 0600 "$DATA_DIR/.env"
for service in "${selected[@]}"; do
  docker compose --env-file "$DATA_DIR/.env" -f "$DATA_DIR/stacks/$service/compose.yaml" config --quiet
done
if (( BOOTSTRAP_PORTAINER )); then
  [[ -n "${seen[portainer]:-}" ]] || die "--bootstrap-portainer exige le service portainer."
  docker compose --env-file "$DATA_DIR/.env" -f "$DATA_DIR/stacks/portainer/compose.yaml" up -d
  echo "[OK] Portainer Server démarré ; terminer son initialisation dans l'interface."
fi
deploy_services=()
for service in "${selected[@]}"; do [[ "$service" == "portainer" ]] || deploy_services+=("$service"); done
if (("${#deploy_services[@]}" > 0)); then
  csv="$(IFS=,; echo "${deploy_services[*]}")"
  python3 "$COMMON_DIR/deployment.py" prepare --profile administration --data-dir "$DATA_DIR" --services "$csv"
  latest="$(find "$DATA_DIR/deployments" -mindepth 1 -maxdepth 1 -type d -name 'administration-*' -printf '%T@ %p\n' | sort -nr | head -n1 | cut -d' ' -f2-)"
  python3 "$COMMON_DIR/verify-target.py" --directory "$latest"
  if [[ "$MODE" == "direct" ]]; then
    python3 "$COMMON_DIR/portainer-import.py" --directory "$latest"
  fi
elif [[ "$MODE" == "direct" ]]; then
  die "Le mode direct exige au moins une stack applicative autre que Portainer Server."
fi
install -d -m 0750 "$STATE_DIR"
printf 'DATA_DIR=%q\nBIND_ADDRESS=%q\nSERVICES=%q\nMODE=%q\nBOOTSTRAP_PORTAINER=%q\nPORTAINER_EXPECT_RUNNING=%q\n' "$DATA_DIR" "$BIND_ADDRESS" "$SERVICES" "$MODE" "$BOOTSTRAP_PORTAINER" "$PORTAINER_EXPECT_RUNNING" > "$STATE_DIR/config.env"
chmod 0600 "$STATE_DIR/config.env"
echo "[OK] Profil Administration préparé."
echo "[INFO] Services facultatifs non démarrés ; les importer avec l'outil commun après initialisation de Portainer."
