#!/usr/bin/env bash
set -Eeuo pipefail

CONFIG_FILE="/etc/vm-preparation/profiles/reseau/config.env"
REQUESTED_SERVICES=""
WAIT_SECONDS=60

die() { echo "[ERREUR] $*" >&2; exit 1; }
usage() {
  echo "Usage: sudo bash check.sh [--services adguardhome|pihole|technitium|unbound|nginx-proxy-manager|traefik] [--wait SECONDS]"
}

while (($#)); do
  case "$1" in
    --services) (($# >= 2)) || die "Valeur manquante pour --services"; REQUESTED_SERVICES="$2"; shift 2 ;;
    --wait) (($# >= 2)) || die "Valeur manquante pour --wait"; WAIT_SECONDS="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) die "Option inconnue : $1" ;;
  esac
done

[[ "$WAIT_SECONDS" =~ ^[0-9]+$ ]] || die "Délai invalide."
[[ -r "$CONFIG_FILE" ]] || die "Profil Réseau non préparé : $CONFIG_FILE absent."
# shellcheck disable=SC1090
source "$CONFIG_FILE"
SERVICES="${REQUESTED_SERVICES:-${SERVICES:-}}"
[[ -n "$SERVICES" ]] || die "Aucun service enregistré dans la configuration."
[[ "$SERVICES" =~ ^(adguardhome|pihole|technitium|unbound|nginx-proxy-manager|traefik)$ ]] || die "Service enregistré invalide."

command -v docker >/dev/null 2>&1 || die "Docker absent."
command -v curl >/dev/null 2>&1 || die "curl absent."
command -v python3 >/dev/null 2>&1 || die "Python 3 absent."
docker info >/dev/null 2>&1 || die "Daemon Docker arrêté ou inaccessible."
[[ -r "$DATA_DIR/.env" ]] || die "Fichier de variables absent : $DATA_DIR/.env"
compose_file="$DATA_DIR/stacks/$SERVICES/compose.yaml"
[[ -r "$compose_file" ]] || die "Compose absent : $compose_file"
docker compose --env-file "$DATA_DIR/.env" -f "$compose_file" config --quiet
echo "[OK] Compose $SERVICES valide."

container_name="reseau-$SERVICES"
case "$SERVICES" in
  adguardhome) admin_ports=(3000 80); dns_port=53 ;;
  pihole) admin_ports=(80); dns_port=53 ;;
  technitium) admin_ports=(5380); dns_port=53 ;;
  unbound) admin_ports=(); dns_port=5335 ;;
  nginx-proxy-manager) admin_ports=(81); dns_port="" ;;
  traefik) admin_ports=(); dns_port="" ;;
esac
host="${BIND_ADDRESS:-127.0.0.1}"

dns_probe() {
  python3 - "$host" "$dns_port" <<'PY'
import secrets, socket, struct, sys
server = sys.argv[1]
port = int(sys.argv[2])
identifier = secrets.randbelow(65536)
# Query NS for the DNS root: no user domain or hard-coded LAN address is needed.
packet = struct.pack("!HHHHHH", identifier, 0x0100, 1, 0, 0, 0) + b"\x00" + struct.pack("!HH", 2, 1)
sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
sock.settimeout(3)
try:
    sock.sendto(packet, (server, port))
    response, _ = sock.recvfrom(4096)
except OSError as exc:
    raise SystemExit(f"DNS UDP/{port} sans réponse : {exc}")
finally:
    sock.close()
if len(response) < 12:
    raise SystemExit("Réponse DNS trop courte.")
reply_id, flags, questions, answers, _, _ = struct.unpack("!HHHHHH", response[:12])
if reply_id != identifier or not (flags & 0x8000):
    raise SystemExit("Réponse DNS invalide ou identifiant incorrect.")
rcode = flags & 0x000F
if rcode:
    raise SystemExit(f"Le serveur DNS répond avec le code RCODE={rcode}.")
if questions != 1:
    raise SystemExit("La réponse DNS ne contient pas la question attendue.")
print(f"[OK] Réponse DNS UDP/{port} reçue de {server} (réponses: {answers}).")
PY
}

check_once() {
  local state code admin_ok=0 port
  state="$(docker inspect --format '{{.State.Status}}' "$container_name" 2>/dev/null || echo absent)"
  if [[ "$state" != running ]]; then
    echo "[ATTENTE] $container_name : $state."
    return 1
  fi
  if [[ -n "$dns_port" ]] && ! dns_probe; then
    echo "[ATTENTE] Le service DNS ne répond pas encore."
    return 1
  fi
  if [[ "$SERVICES" != unbound ]]; then
    for port in "${admin_ports[@]}"; do
      code="$(curl --silent --output /dev/null --max-time 4 --write-out '%{http_code}' "http://$host:$port/" || true)"
      if [[ "$code" =~ ^[23][0-9][0-9]$ ]]; then
        echo "[OK] Interface d'administration HTTP sur $host:$port (HTTP $code)."
        admin_ok=1
      fi
    done
  fi
  if [[ "$SERVICES" == unbound ]]; then
    admin_ok=1
    echo "[INFO] Unbound ne fournit pas d’interface Web ; administration par fichier de configuration."
  elif [[ "$SERVICES" == traefik ]]; then
    admin_ok=1
    echo "[INFO] Traefik est actif. Les routes ne seront testables qu'après ajout d'une configuration dynamique."
  fi
  if [[ "$SERVICES" == nginx-proxy-manager && $admin_ok -eq 0 ]]; then
    echo "[ATTENTE] Interface d'administration Nginx Proxy Manager non joignable sur le port 81."
    return 1
  fi
  if (( admin_ok == 0 )); then
    echo "[ATTENTE] Interface d'administration non joignable sur les ports attendus : ${admin_ports[*]}."
    return 1
  fi
  echo "[OK] $container_name est actif."
}

deadline=$((SECONDS + WAIT_SECONDS))
while :; do
  if check_once; then
    echo "[OK] Le service $SERVICES est opérationnel."
    exit 0
  fi
  if (( SECONDS >= deadline )); then
    docker logs --tail 30 "$container_name" 2>&1 || true
    die "Délai dépassé. Consulter les journaux Docker/Portainer."
  fi
  sleep 5
done
