#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_FILE="/etc/vm-preparation/profiles/divertissement/config.env"
STATE_FILE="/etc/vm-preparation/profiles/divertissement/deployments.json"
SERVICES=""
if [[ -r "$CONFIG_FILE" ]]; then
  # shellcheck disable=SC1090
  source "$CONFIG_FILE"
fi
SERVICES="${SERVICES:-jellyfin}"
FORCE_UPDATE=0
WAIT_SECONDS=180
usage() { echo "Usage: sudo bash portainer.sh deploy|check [--services LIST] [--force-update] [--wait SECONDS]"; }
if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then usage; exit 0; fi
die() { echo "[ERREUR] $*" >&2; exit 1; }
log() { echo "[INFO] $*"; }
(($#)) || { usage; exit 2; }
ACTION="$1"; shift
while (($#)); do
  case "$1" in
    --services) (($# >= 2)) || die "Valeur manquante"; SERVICES="$2"; shift 2 ;;
    --force-update) FORCE_UPDATE=1; shift ;;
    --wait) (($# >= 2)) || die "Valeur manquante"; WAIT_SECONDS="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) die "Option inconnue : $1" ;;
  esac
done
[[ "$ACTION" == "deploy" || "$ACTION" == "check" ]] || die "Action attendue : deploy ou check."
[[ "$SERVICES" =~ ^(jellyfin|navidrome|audiobookshelf|kavita|immich)(,(jellyfin|navidrome|audiobookshelf|kavita|immich))*$ ]] || die "Liste de services invalide."
[[ "$WAIT_SECONDS" =~ ^[0-9]+$ ]] || die "Délai invalide."
[[ "$EUID" -eq 0 ]] || die "Exécuter avec sudo ou depuis une session root."
[[ -r "$CONFIG_FILE" ]] || die "Configuration absente. Exécuter install.sh d'abord."
[[ -r "$DATA_DIR/.env" ]] || die "Fichier de variables local absent : $DATA_DIR/.env"
# shellcheck disable=SC1090
source "$DATA_DIR/.env"
source "$SCRIPT_DIR/lib/portainer-api.sh"
command -v curl >/dev/null 2>&1 || die "curl est requis."
command -v jq >/dev/null 2>&1 || die "jq est requis."
portainer_api_init
endpoint="$(portainer_api GET "/endpoints/$ENDPOINT_ID")"
[[ "$(jq -r '.Status // 0' <<< "$endpoint")" == "1" ]] || die "L'environnement Portainer $ENDPOINT_ID n'est pas en ligne."
endpoint_type="$(jq -r '.Type // 0' <<< "$endpoint")"
[[ "$endpoint_type" == "1" || "$endpoint_type" == "2" || "$endpoint_type" == "4" ]] || die "L'environnement choisi n'est pas un endpoint Docker."
docker_info="$(portainer_api GET "/endpoints/$ENDPOINT_ID/docker/info")"
[[ "$(jq -r '.Swarm.LocalNodeState // "inactive"' <<< "$docker_info")" != "active" ]] || die "Cet endpoint est Swarm. Le profil cible Docker standalone."
remote_host="$(jq -r '.Name // empty' <<< "$docker_info")"
local_host="$(hostname)"
[[ -n "$remote_host" && "${remote_host,,}" == "${local_host,,}" ]] || die "L'endpoint Portainer pointe vers '$remote_host', pas vers cette VM ('$local_host')."

mkdir -p "$(dirname "$STATE_FILE")"
chmod 0700 "$(dirname "$STATE_FILE")"
[[ -f "$STATE_FILE" ]] || printf '{}\n' > "$STATE_FILE"
chmod 0600 "$STATE_FILE"
stack_name() { printf 'divertissement-%s' "$1"; }
container_name() { if [[ "$1" == "immich" ]]; then printf "divertissement-immich-server"; else printf "divertissement-%s" "$1"; fi; }
port_for() { case "$1" in jellyfin) echo 8096 ;; navidrome) echo 4533 ;; audiobookshelf) echo 13378 ;; kavita) echo 5000 ;; immich) echo 2283 ;; esac; }
image_variable() { case "$1" in jellyfin) echo JELLYFIN_IMAGE ;; navidrome) echo NAVIDROME_IMAGE ;; audiobookshelf) echo AUDIOBOOKSHELF_IMAGE ;; kavita) echo KAVITA_IMAGE ;; esac; }
env_for() {
  local service="$1" image_key image_value
  if [[ "$service" == "immich" ]]; then
    local secret_file result
    secret_file="$(mktemp)"
    chmod 0600 "$secret_file"
    printf '%s' "$DB_PASSWORD" > "$secret_file"
    if ! result="$(jq -n --rawfile db_password "$secret_file" \
      --arg upload "$IMMICH_UPLOAD_DIR" --arg db "$IMMICH_DB_DIR" --arg external "$IMMICH_EXTERNAL_LIBRARY_DIR" \
      --arg data "$DATA_DIR" --arg bind "$BIND_ADDRESS" --arg tz "$TZ" --arg version "$IMMICH_VERSION" \
      --arg db_user "$DB_USERNAME" --arg db_name "$DB_DATABASE_NAME" \
      --arg puid "$PUID" --arg pgid "$PGID" \
      '[{name:"IMMICH_UPLOAD_DIR",value:$upload},{name:"IMMICH_DB_DIR",value:$db},{name:"IMMICH_EXTERNAL_LIBRARY_DIR",value:$external},
        {name:"DB_PASSWORD",value:$db_password},{name:"DB_USERNAME",value:$db_user},
        {name:"DB_DATABASE_NAME",value:$db_name},{name:"IMMICH_VERSION",value:$version},
        {name:"DATA_DIR",value:$data},{name:"BIND_ADDRESS",value:$bind},
        {name:"PUID",value:$puid},{name:"PGID",value:$pgid},{name:"TZ",value:$tz}]')"; then
      rm -f "$secret_file"
      return 1
    fi
    rm -f "$secret_file"
    printf '%s\n' "$result"
    return
  fi
  image_key="$(image_variable "$service")"
  image_value="${!image_key}"
  local storage_key storage_value
  case "$service" in
    jellyfin) storage_key=JELLYFIN_MEDIA_DIR; storage_value="$JELLYFIN_MEDIA_DIR" ;;
    navidrome) storage_key=NAVIDROME_MUSIC_DIR; storage_value="$NAVIDROME_MUSIC_DIR" ;;
    audiobookshelf) storage_key=AUDIOBOOKSHELF_LIBRARY_DIR; storage_value="$AUDIOBOOKSHELF_LIBRARY_DIR" ;;
    kavita) storage_key=KAVITA_LIBRARY_DIR; storage_value="$KAVITA_LIBRARY_DIR" ;;
  esac
  jq -n --arg storage_key "$storage_key" --arg storage_value "$storage_value" --arg data "$DATA_DIR" --arg bind "$BIND_ADDRESS" \
    --arg puid "$PUID" --arg pgid "$PGID" --arg tz "$TZ" \
    --arg image_key "$image_key" --arg image_value "$image_value" \
    '[{name:$storage_key,value:$storage_value},{name:"DATA_DIR",value:$data},
      {name:"BIND_ADDRESS",value:$bind},{name:"PUID",value:$puid},
      {name:"PGID",value:$pgid},{name:"TZ",value:$tz},
      {name:$image_key,value:$image_value}]'
}
hash_text() { printf '%s' "$1" | sha256sum | awk '{print $1}'; }
save_state() {
  local service="$1" stack_id="$2" compose_hash="$3" env_hash="$4" tmp
  tmp="$(mktemp "$(dirname "$STATE_FILE")/.deployments.XXXXXX")"
  jq --arg service "$service" --argjson endpoint "$ENDPOINT_ID" \
     --argjson stack_id "$stack_id" --arg compose_hash "$compose_hash" --arg env_hash "$env_hash" \
     '.[$service]={endpoint_id:$endpoint,stack_id:$stack_id,compose_sha256:$compose_hash,env_sha256:$env_hash}' \
     "$STATE_FILE" > "$tmp"
  chmod 0600 "$tmp"
  mv -f "$tmp" "$STATE_FILE"
}
backup_remote() {
  local service="$1" compose="$2" env_json="$3" stamp dir
  stamp="$(date +%Y%m%d-%H%M%S)-$$"
  dir="$DATA_DIR/backups/portainer"
  install -d -m 0700 "$dir"
  printf '%s\n' "$compose" > "$dir/$(stack_name "$service")-$stamp.compose.yaml"
  printf '%s\n' "$env_json" > "$dir/$(stack_name "$service")-$stamp.env.json"
  chmod 0600 "$dir/$(stack_name "$service")-$stamp."*
  log "Ancienne définition de $(stack_name "$service") sauvegardée dans $dir."
}
deploy_one() {
  local service="$1" name compose_path compose env_json desired_hash desired_env_hash
  local stacks matches count stack_id details remote_file remote_compose remote_env remote_hash remote_env_hash
  local recorded_hash recorded_env_hash recorded_endpoint body_file response
  name="$(stack_name "$service")"
  compose_path="$DATA_DIR/stacks/$service/compose.yaml"
  [[ -r "$compose_path" ]] || die "Compose absent : $compose_path"
  compose="$(<"$compose_path")"
  env_json="$(env_for "$service")"
  desired_hash="$(hash_text "$compose")"
  desired_env_hash="$(hash_text "$(jq -cS 'sort_by(.name)' <<< "$env_json")")"
  stacks="$(portainer_api GET "/stacks")"
  matches="$(jq --arg name "$name" --argjson endpoint "$ENDPOINT_ID" '[.[] | select(.Name == $name and .EndpointId == $endpoint)]' <<< "$stacks")"
  count="$(jq 'length' <<< "$matches")"
  if [[ "$count" == "0" ]]; then
    body_file="$(mktemp)"
    jq -n --arg name "$name" --arg compose "$compose" --argjson env "$env_json" \
      '{Name:$name,StackFileContent:$compose,Env:$env,FromAppTemplate:false}' > "$body_file"
    response="$(portainer_api POST "/stacks/create/standalone/string?endpointId=$ENDPOINT_ID" "$body_file")"
    rm -f "$body_file"
    stack_id="$(jq -r '.Id // empty' <<< "$response")"
    [[ "$stack_id" =~ ^[0-9]+$ ]] || die "Portainer n'a pas retourné l'identifiant de la stack $name."
    save_state "$service" "$stack_id" "$desired_hash" "$desired_env_hash"
    log "Stack $name créée dans Portainer (ID $stack_id)."
    return
  fi
  [[ "$count" == "1" ]] || die "Plusieurs stacks nommées $name sont présentes sur cet endpoint."
  stack_id="$(jq -r '.[0].Id' <<< "$matches")"
  details="$(portainer_api GET "/stacks/$stack_id")"
  remote_file="$(portainer_api GET "/stacks/$stack_id/file?endpointId=$ENDPOINT_ID")"
  remote_compose="$(jq -r '.StackFileContent // empty' <<< "$remote_file")"
  [[ -n "$remote_compose" ]] || die "Impossible de lire le Compose distant de $name ; aucune mise à jour effectuée."
  remote_env="$(jq -cS '(.Env // []) | sort_by(.name)' <<< "$details")"
  remote_hash="$(hash_text "$remote_compose")"
  remote_env_hash="$(hash_text "$remote_env")"
  if [[ "$remote_hash" == "$desired_hash" && "$remote_env_hash" == "$desired_env_hash" ]]; then
    save_state "$service" "$stack_id" "$desired_hash" "$desired_env_hash"
    log "Stack $name déjà conforme ; aucune modification."
    return
  fi
  recorded_hash="$(jq -r --arg service "$service" '.[$service].compose_sha256 // empty' "$STATE_FILE")"
  recorded_env_hash="$(jq -r --arg service "$service" '.[$service].env_sha256 // empty' "$STATE_FILE")"
  recorded_endpoint="$(jq -r --arg service "$service" '.[$service].endpoint_id // empty' "$STATE_FILE")"
  if [[ "$recorded_endpoint" == "$ENDPOINT_ID" && "$remote_hash" == "$recorded_hash" && "$remote_env_hash" == "$recorded_env_hash" ]]; then
    log "Stack $name inchangée depuis le dernier déploiement géré ; mise à jour contrôlée."
  elif (( FORCE_UPDATE )); then
    backup_remote "$service" "$remote_compose" "$remote_env"
    log "Écart détecté sur $name ; remplacement autorisé par --force-update."
  else
    die "La stack $name diffère de la version gérée ou n'a pas d'état local. Possible modification dans Portainer. Vérifier et sauvegarder, puis relancer avec --force-update pour autoriser explicitement le remplacement."
  fi
  body_file="$(mktemp)"
  jq -n --arg compose "$compose" --argjson env "$env_json" \
    '{StackFileContent:$compose,Env:$env,PullImage:true,Prune:false}' > "$body_file"
  portainer_api PUT "/stacks/$stack_id?endpointId=$ENDPOINT_ID" "$body_file" >/dev/null
  rm -f "$body_file"
  save_state "$service" "$stack_id" "$desired_hash" "$desired_env_hash"
  log "Stack $name mise à jour dans Portainer (ID $stack_id)."
}
check_one() {
  local service="$1" name port stacks matches containers container_state code expected
  local -a expected_containers=()
  name="$(stack_name "$service")"
  port="$(port_for "$service")"
  stacks="$(portainer_api GET "/stacks")"
  matches="$(jq --arg name "$name" --argjson endpoint "$ENDPOINT_ID" '[.[] | select(.Name == $name and .EndpointId == $endpoint)]' <<< "$stacks")"
  [[ "$(jq 'length' <<< "$matches")" == "1" ]] || { echo "[ATTENTE] Stack Portainer $name absente ou ambiguë."; return 1; }
  containers="$(portainer_api GET "/endpoints/$ENDPOINT_ID/docker/containers/json?all=1")"
  if [[ "$service" == "immich" ]]; then
    expected_containers=(divertissement-immich-server divertissement-immich-machine-learning divertissement-immich-valkey divertissement-immich-postgres)
  else
    expected_containers=("$(container_name "$service")")
  fi
  for expected in "${expected_containers[@]}"; do
    container_state="$(jq -r --arg expected "/$expected" '[.[] | select((.Names // []) | index($expected))][0].State // "absent"' <<< "$containers")"
    [[ "$container_state" == "running" ]] || { echo "[ATTENTE] Conteneur $expected : $container_state."; return 1; }
  done
  local health_host="${BIND_ADDRESS:-localhost}"
  code="$(curl --silent --output /dev/null --max-time 5 --write-out '%{http_code}' "http://$health_host:$port/" || true)"
  [[ "$code" =~ ^[23][0-9][0-9]$ ]] || { echo "[ATTENTE] $name : HTTP ${code:-aucune réponse} sur $health_host:$port."; return 1; }
  echo "[OK] $name : conteneur actif et HTTP $code."
}
case "$ACTION" in
  deploy) for service in ${SERVICES//,/ }; do deploy_one "$service"; done ;;
  check)
    deadline=$((SECONDS + WAIT_SECONDS))
    pending="$SERVICES"
    while :; do
      remaining=()
      for service in ${pending//,/ }; do check_one "$service" || remaining+=("$service"); done
      if (("${#remaining[@]}" == 0)); then log "Tous les services sélectionnés sont opérationnels."; exit 0; fi
      if (( SECONDS >= deadline )); then die "Délai dépassé. Services non prêts : ${remaining[*]}. Consulter Portainer et les journaux des conteneurs."; fi
      pending="$(IFS=,; echo "${remaining[*]}")"
      sleep 5
    done
    ;;
esac
