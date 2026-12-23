#!/usr/bin/env bash
set -Eeuo pipefail
CONFIG_FILE="/etc/vm-preparation/profiles/reseau/config.env"
REQUESTED_SERVICES=""
WAIT_SECONDS=60
die() { echo "[ERREUR] $*" >&2; exit 1; }
usage() {
  cat <<'EOF'
Usage: sudo bash check.sh [--services LIST] [--wait SECONDS]
  --services LIST  adguardhome,pihole,technitium,unbound,nginx-proxy-manager,traefik,kea
                   (séparés par des virgules) ; sans cette option, toutes les
                   stacks préparées dans DATA_DIR/stacks sont vérifiées.
  --wait SECONDS   Délai maximal par service (défaut : 60).
EOF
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
[[ -n "${DATA_DIR:-}" && "$DATA_DIR" = /* ]] || die "DATA_DIR absent ou invalide dans la configuration."
[[ -d "$DATA_DIR/stacks" ]] || die "Aucun dossier de stacks : $DATA_DIR/stacks"
declare -a services=()
if [[ -n "$REQUESTED_SERVICES" ]]; then
  IFS=',' read -r -a services <<< "$REQUESTED_SERVICES"
else
  shopt -s nullglob
  for compose_file in "$DATA_DIR"/stacks/*/compose.yaml; do
    services+=("$(basename "$(dirname "$compose_file")")")
  done
  shopt -u nullglob
fi
(( ${#services[@]} > 0 )) || die "Aucune stack Réseau préparée à vérifier."
declare -A seen=()
for service in "${services[@]}"; do
  [[ "$service" =~ ^(adguardhome|pihole|technitium|unbound|nginx-proxy-manager|traefik|kea)$ ]] || die "Service invalide : $service"
  [[ -z "${seen[$service]:-}" ]] || die "Service sélectionné plusieurs fois : $service"
  seen[$service]=1
done
command -v docker >/dev/null 2>&1 || die "Docker absent."
docker info >/dev/null 2>&1 || die "Daemon Docker arrêté ou inaccessible."
command -v python3 >/dev/null 2>&1 || die "Python 3 absent."
for service in "${services[@]}"; do
  case "$service" in
    adguardhome|pihole|technitium|nginx-proxy-manager) command -v curl >/dev/null 2>&1 || die "curl requis pour vérifier les interfaces Web." ;;
  esac
done
[[ -r "$DATA_DIR/.env" ]] || die "Fichier de variables absent : $DATA_DIR/.env"
host="${BIND_ADDRESS:-127.0.0.1}"
dns_probe() {
  python3 - "$host" "$2" <<'PY'
import secrets, socket, struct, sys
server, port = sys.argv[1], int(sys.argv[2])
identifier = secrets.randbelow(65536)
question = b"\x00" + struct.pack("!HH", 2, 1)
packet = struct.pack("!HHHHHH", identifier, 0x0100, 1, 0, 0, 0) + question
def validate(response):
    if len(response) < 12:
        raise RuntimeError("Réponse DNS trop courte.")
    reply_id, flags, questions, answers, _, _ = struct.unpack("!HHHHHH", response[:12])
    if reply_id != identifier or not (flags & 0x8000) or questions != 1:
        raise RuntimeError("Réponse DNS invalide.")
    rcode = flags & 0x000F
    if rcode:
        raise RuntimeError(f"Le serveur DNS répond avec RCODE={rcode}.")
    return answers
udp = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
udp.settimeout(3)
try:
    udp.sendto(packet, (server, port))
    response, _ = udp.recvfrom(4096)
    answers = validate(response)
finally:
    udp.close()
tcp = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
tcp.settimeout(3)
try:
    tcp.connect((server, port))
    tcp.sendall(struct.pack("!H", len(packet)) + packet)
    def recv_exact(size):
        data = bytearray()
        while len(data) < size:
            part = tcp.recv(size - len(data))
            if not part:
                raise RuntimeError("Réponse DNS TCP interrompue.")
            data.extend(part)
        return bytes(data)
    header = recv_exact(2)
    size = struct.unpack("!H", header)[0]
    validate(recv_exact(size))
finally:
    tcp.close()
print(f"[OK] DNS UDP et TCP/{port} répond depuis {server} (réponses UDP : {answers}).")
PY
}
dnssec_probe() {
  python3 - "$host" "$1" <<'PY'
import secrets, socket, struct, sys
server, port = sys.argv[1], int(sys.argv[2])
identifier = secrets.randbelow(65536)
qname = b"\x00"  # DNS root zone; no user domain is assumed.
question = qname + struct.pack("!HH", 48, 1)
opt = b"\x00" + struct.pack("!HHIH", 41, 1232, 0x8000, 0)
packet = struct.pack("!HHHHHH", identifier, 0x0120, 1, 0, 0, 1) + question + opt
sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
sock.settimeout(5)
try:
    sock.sendto(packet, (server, port))
    response, _ = sock.recvfrom(4096)
finally:
    sock.close()
if len(response) < 12:
    raise SystemExit("Réponse DNSSEC trop courte.")
reply_id, flags, questions, answers, _, _ = struct.unpack("!HHHHHH", response[:12])
if reply_id != identifier or not (flags & 0x8000) or questions != 1 or answers < 1 or (flags & 0x000F):
    raise SystemExit("Réponse DNSSEC invalide ou en erreur.")
if not (flags & 0x0020):
    raise SystemExit("Le bit AD est absent : réponse non confirmée comme validée DNSSEC.")
print("[OK] La réponse DNSKEY de la racine est marquée AD (DNSSEC validé).")
PY
}

check_once() {
  local service="$1" container_name="reseau-$1" state code admin_ok=0 port dns_port=""
  local -a admin_ports=()
  case "$service" in
    adguardhome) admin_ports=(3000 80); dns_port=53 ;;
    pihole) admin_ports=(80); dns_port=53 ;;
    technitium) admin_ports=(5380); dns_port=53 ;;
    unbound) dns_port=5335 ;;
    nginx-proxy-manager) admin_ports=(81) ;;
    kea) ;;
    traefik) ;;
  esac
  local compose_file="$DATA_DIR/stacks/$service/compose.yaml"
  [[ -r "$compose_file" ]] || { echo "[ERREUR] Compose absent : $compose_file"; return 1; }
  if ! docker compose --env-file "$DATA_DIR/.env" -f "$compose_file" config --quiet; then
    echo "[ERREUR] Compose $service invalide."
    return 1
  fi
  state="$(docker inspect --format '{{.State.Status}}' "$container_name" 2>/dev/null || echo absent)"
  if [[ "$state" != running ]]; then
    echo "[ATTENTE] $container_name : $state."
    return 1
  fi
  if [[ -n "$dns_port" ]] && ! dns_probe "$service" "$dns_port"; then
    echo "[ATTENTE] Le service DNS $service ne répond pas en UDP et TCP."
    return 1
  fi
  if [[ "$service" == unbound ]] && ! dnssec_probe "$dns_port"; then
    echo "[ATTENTE] La validation DNSSEC Unbound n’est pas confirmée."
    return 1
  fi
  case "$service" in
    kea)
      kea_interface="$(python3 - "$DATA_DIR/kea/conf/kea-dhcp4.conf" <<'PY'
import json,sys
with open(sys.argv[1], encoding="utf-8") as stream:
    configured = json.load(stream)["Dhcp4"]["interfaces-config"]["interfaces"][0]
    print(configured.split("/", 1)[0])
PY
)"
      if ! ip link show dev "$kea_interface" >/dev/null 2>&1; then
        echo "[ERREUR] Interface configurée pour Kea absente de l'hôte."
        return 1
      fi
      if ! docker exec "$container_name" kea-dhcp4 -t /etc/kea/kea-dhcp4.conf >/dev/null 2>&1; then
        echo "[ATTENTE] Configuration Kea DHCPv4 invalide."
        return 1
      fi
      if [[ ! -d "$DATA_DIR/kea/leases" || ! -w "$DATA_DIR/kea/leases" ]]; then
        echo "[ATTENTE] Le dossier persistant des baux Kea est absent ou non accessible en écriture sur l'hôte."
        return 1
      fi
      admin_ok=1
      echo "[OK] Kea : configuration validée, interface présente et stockage des baux accessible." ;;
    unbound)
      admin_ok=1
      echo "[INFO] Unbound ne fournit pas d'interface Web ; administration par fichier de configuration." ;;
    traefik)
      if docker exec "$container_name" traefik healthcheck --ping >/dev/null 2>&1; then
        admin_ok=1
        echo "[OK] Contrôle ping interne Traefik réussi."
      else
        echo "[ATTENTE] Le contrôle de santé Traefik échoue."
        return 1
      fi ;;
    *)
      for port in "${admin_ports[@]}"; do
        code="$(curl --silent --output /dev/null --max-time 4 --write-out '%{http_code}' "http://$host:$port/" || true)"
        if [[ "$code" =~ ^[23][0-9][0-9]$ ]]; then
          echo "[OK] Interface HTTP $service sur $host:$port (HTTP $code)."
          admin_ok=1
        fi
      done
      if (( admin_ok == 0 )); then
        echo "[ATTENTE] Interface d'administration $service non joignable : ports ${admin_ports[*]}."
        return 1
      fi ;;
  esac
  echo "[OK] $container_name est actif et répond aux contrôles."
}
failures=0
for service in "${services[@]}"; do
  echo
  echo "=== Vérification : $service ==="
  deadline=$((SECONDS + WAIT_SECONDS))
  while :; do
    if check_once "$service"; then break; fi
    if (( SECONDS >= deadline )); then
      docker logs --tail 30 "reseau-$service" 2>&1 || true
      echo "[ERREUR] Délai dépassé pour $service." >&2
      failures=$((failures + 1))
      break
    fi
    sleep 5
  done
done
if (( failures > 0 )); then die "$failures service(s) en échec."; fi
echo
echo "[OK] Tous les services sélectionnés sont opérationnels (${#services[@]})."
