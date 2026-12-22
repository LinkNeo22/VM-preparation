#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PROFILE_STATE_DIR="/etc/vm-preparation/profiles/divertissement"
CONFIG_FILE="$PROFILE_STATE_DIR/config.env"
API_KEY_FILE="$PROFILE_STATE_DIR/portainer-api-key"
JELLYFIN_MEDIA_DIR=""
NAVIDROME_MUSIC_DIR=""
AUDIOBOOKSHELF_LIBRARY_DIR=""
KAVITA_LIBRARY_DIR=""
DATA_DIR="/opt/homelab/divertissement"
BIND_ADDRESS=""
PORTAINER_URL=""
ENDPOINT_ID=""
CA_CERT=""
SERVICES="jellyfin,navidrome,audiobookshelf,kavita"
PUID="${SUDO_UID:-1000}"
PGID="${SUDO_GID:-1000}"
TZ="Europe/Paris"
FORCE_CONFIG=0

usage() {
  echo "Usage: sudo bash configure.sh --portainer-url HTTPS_URL --endpoint-id ID [--jellyfin-media-dir PATH] [--navidrome-music-dir PATH] [--audiobookshelf-library-dir PATH] [--kavita-library-dir PATH] [options]"
}
die() { echo "[ERREUR] $*" >&2; exit 1; }
log() { echo "[INFO] $*"; }

while (($#)); do
  case "$1" in
    --jellyfin-media-dir) (($# >= 2)) || die "Valeur manquante"; JELLYFIN_MEDIA_DIR="$2"; shift 2 ;;
    --navidrome-music-dir) (($# >= 2)) || die "Valeur manquante"; NAVIDROME_MUSIC_DIR="$2"; shift 2 ;;
    --audiobookshelf-library-dir) (($# >= 2)) || die "Valeur manquante"; AUDIOBOOKSHELF_LIBRARY_DIR="$2"; shift 2 ;;
    --kavita-library-dir) (($# >= 2)) || die "Valeur manquante"; KAVITA_LIBRARY_DIR="$2"; shift 2 ;;
    --data-dir) (($# >= 2)) || die "Valeur manquante"; DATA_DIR="$2"; shift 2 ;;
    --bind) (($# >= 2)) || die "Valeur manquante"; BIND_ADDRESS="$2"; shift 2 ;;
    --services) (($# >= 2)) || die "Valeur manquante"; SERVICES="$2"; shift 2 ;;
    --portainer-url) (($# >= 2)) || die "Valeur manquante"; PORTAINER_URL="$2"; shift 2 ;;
    --endpoint-id) (($# >= 2)) || die "Valeur manquante"; ENDPOINT_ID="$2"; shift 2 ;;
    --ca-cert) (($# >= 2)) || die "Valeur manquante"; CA_CERT="$2"; shift 2 ;;
    --puid) (($# >= 2)) || die "Valeur manquante"; PUID="$2"; shift 2 ;;
    --pgid) (($# >= 2)) || die "Valeur manquante"; PGID="$2"; shift 2 ;;
    --tz) (($# >= 2)) || die "Valeur manquante"; TZ="$2"; shift 2 ;;
    --force-config) FORCE_CONFIG=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "Option inconnue : $1" ;;
  esac
done

[[ "$EUID" -eq 0 ]] || die "Exécuter avec sudo."
[[ "$DATA_DIR" = /* && "$DATA_DIR" =~ ^/[A-Za-z0-9_./-]+$ ]] || die "DATA_DIR doit être absolu et ne contenir que des caractères simples."
path_regex='^/[A-Za-z0-9_./ -]+$'
for key in JELLYFIN_MEDIA_DIR NAVIDROME_MUSIC_DIR AUDIOBOOKSHELF_LIBRARY_DIR KAVITA_LIBRARY_DIR; do
  value="${!key}"
  [[ -z "$value" || "$value" =~ $path_regex ]] || die "$key doit être un chemin absolu (lettres, chiffres, /, _, ., - et espaces)."
done
[[ "$PORTAINER_URL" =~ ^https://[^[:space:]]+$ ]] || die "PORTAINER_URL doit utiliser HTTPS."
PORTAINER_URL="${PORTAINER_URL%/}"
[[ "$ENDPOINT_ID" =~ ^[0-9]+$ ]] || die "ENDPOINT_ID doit être numérique."
[[ "$SERVICES" =~ ^(jellyfin|navidrome|audiobookshelf|kavita)(,(jellyfin|navidrome|audiobookshelf|kavita))*$ ]] || die "Liste de services invalide."
[[ "$PUID" =~ ^[0-9]+$ && "$PGID" =~ ^[0-9]+$ ]] || die "PUID/PGID invalides."
[[ "$TZ" =~ ^[A-Za-z0-9_+/-]+$ ]] || die "Fuseau horaire invalide."
[[ -z "$CA_CERT" || -r "$CA_CERT" ]] || die "Certificat CA absent ou illisible."
command -v python3 >/dev/null 2>&1 || die "python3 est requis."

for service in ${SERVICES//,/ }; do
  case "$service" in
    jellyfin) value="$JELLYFIN_MEDIA_DIR" ;;
    navidrome) value="$NAVIDROME_MUSIC_DIR" ;;
    audiobookshelf) value="$AUDIOBOOKSHELF_LIBRARY_DIR" ;;
    kavita) value="$KAVITA_LIBRARY_DIR" ;;
  esac
  [[ -n "$value" && -d "$value" ]] || die "Le stockage de $service est absent ou non monté : $value"
done

if [[ -n "$BIND_ADDRESS" ]]; then
  python3 - "$BIND_ADDRESS" <<'PY'
import ipaddress, sys
try:
    ip = ipaddress.ip_address(sys.argv[1])
    if ip.version != 4 or ip.is_unspecified or ip.is_multicast or ip.is_loopback:
        raise ValueError()
except ValueError:
    raise SystemExit("BIND_ADDRESS doit être une IPv4 LAN utilisable ou vide.")
PY
  command -v ip >/dev/null 2>&1 || die "iproute2 est requis pour vérifier l'adresse fournie."
  ip -o -4 addr show | awk '{split($4,a,"/"); print a[1]}' | grep -Fxq "$BIND_ADDRESS" || die "$BIND_ADDRESS n'est pas attribuée à cette VM."
fi

env_content="$(printf 'JELLYFIN_MEDIA_DIR="%s"\nNAVIDROME_MUSIC_DIR="%s"\nAUDIOBOOKSHELF_LIBRARY_DIR="%s"\nKAVITA_LIBRARY_DIR="%s"\nDATA_DIR=%s\nBIND_ADDRESS=%s\nPUID=%s\nPGID=%s\nTZ=%s\nJELLYFIN_IMAGE=jellyfin/jellyfin:12.4\nNAVIDROME_IMAGE=navidrome/navidrome:0.65.0\nAUDIOBOOKSHELF_IMAGE=ghcr.io/advplyr/audiobookshelf:2.39.0\nKAVITA_IMAGE=ghcr.io/kareadita/kavita:0.9.2\n' "$JELLYFIN_MEDIA_DIR" "$NAVIDROME_MUSIC_DIR" "$AUDIOBOOKSHELF_LIBRARY_DIR" "$KAVITA_LIBRARY_DIR" "$DATA_DIR" "$BIND_ADDRESS" "$PUID" "$PGID" "$TZ")"
config_content=""
for key in PORTAINER_URL ENDPOINT_ID CA_CERT JELLYFIN_MEDIA_DIR NAVIDROME_MUSIC_DIR AUDIOBOOKSHELF_LIBRARY_DIR KAVITA_LIBRARY_DIR DATA_DIR BIND_ADDRESS PUID PGID TZ API_KEY_FILE; do
  value="${!key:-}"
  printf -v quoted '%q' "$value"
  config_content+="$key=$quoted"$'\n'
done

preflight_target() {
  local target="$1" content="$2"
  if [[ -e "$target" ]] && ! cmp -s <(printf '%s' "$content") "$target" && (( FORCE_CONFIG == 0 )); then
    die "$target existe et diffère. Utiliser --force-config après sauvegarde."
  fi
}
preflight_target "$DATA_DIR/.env" "$env_content"
preflight_target "$CONFIG_FILE" "$config_content"
for service in ${SERVICES//,/ }; do
  target_file="$DATA_DIR/stacks/$service/compose.yaml"
  source_file="$SCRIPT_DIR/stacks/$service/compose.yaml"
  [[ -r "$source_file" ]] || die "Compose source absent : $source_file"
  if [[ -e "$target_file" ]] && ! cmp -s "$source_file" "$target_file" && (( FORCE_CONFIG == 0 )); then
    die "$target_file diffère du dépôt. Utiliser --force-config après vérification."
  fi
  case "$service" in
    jellyfin) dirs=("$DATA_DIR/jellyfin/config" "$DATA_DIR/jellyfin/cache") ;;
    navidrome) dirs=("$DATA_DIR/navidrome") ;;
    audiobookshelf) dirs=("$DATA_DIR/audiobookshelf/config" "$DATA_DIR/audiobookshelf/metadata") ;;
    kavita) dirs=("$DATA_DIR/kavita") ;;
  esac
  for dir in "${dirs[@]}"; do
    [[ ! -e "$dir" || -d "$dir" ]] || die "$dir existe mais n'est pas un dossier."
  done
done

write_file() {
  local target="$1" content="$2" mode="$3" force="$4" tmp backup
  if [[ -e "$target" ]] && cmp -s <(printf '%s' "$content") "$target"; then
    log "Configuration identique conservée : $target"
    return
  fi
  if [[ -e "$target" && "$force" != "1" ]]; then
    die "$target existe et diffère. Utiliser --force-config après sauvegarde."
  fi
  if [[ -e "$target" ]]; then
    backup="$target.$(date +%Y%m%d-%H%M%S)-$$.bak"
    cp -a "$target" "$backup"
    log "Sauvegarde créée : $backup"
  fi
  tmp="$(mktemp "$(dirname "$target")/.tmp.XXXXXX")"
  printf '%s' "$content" > "$tmp"
  chmod "$mode" "$tmp"
  mv -f "$tmp" "$target"
}

install -d -m 0700 "$PROFILE_STATE_DIR"
install -d -m 0750 "$DATA_DIR" "$DATA_DIR/stacks"
for service in ${SERVICES//,/ }; do
  install -d -m 0750 "$DATA_DIR/stacks/$service"
  case "$service" in
    jellyfin) dirs=("$DATA_DIR/jellyfin/config" "$DATA_DIR/jellyfin/cache") ;;
    navidrome) dirs=("$DATA_DIR/navidrome") ;;
    audiobookshelf) dirs=("$DATA_DIR/audiobookshelf/config" "$DATA_DIR/audiobookshelf/metadata") ;;
    kavita) dirs=("$DATA_DIR/kavita") ;;
  esac
  for dir in "${dirs[@]}"; do install -d -m 0750 -o "$PUID" -g "$PGID" "$dir"; done
done

write_file "$DATA_DIR/.env" "$env_content" 0640 "$FORCE_CONFIG"
for service in ${SERVICES//,/ }; do
  source_file="$SCRIPT_DIR/stacks/$service/compose.yaml"
  target_file="$DATA_DIR/stacks/$service/compose.yaml"
  if [[ -e "$target_file" ]] && cmp -s "$source_file" "$target_file"; then
    log "Compose identique conservé : $target_file"
  else
    if [[ -e "$target_file" ]]; then
      backup="$target_file.$(date +%Y%m%d-%H%M%S)-$$.bak"
      cp -a "$target_file" "$backup"
      log "Ancien Compose sauvegardé : $backup"
    fi
    install -m 0640 "$source_file" "$target_file"
  fi
done
write_file "$CONFIG_FILE" "$config_content" 0600 "$FORCE_CONFIG"
chmod 0750 "$PROFILE_STATE_DIR" "$DATA_DIR"
log "Préparation locale terminée. Aucun conteneur n'a été créé ou supprimé."
\n'* && "$value" != *'"'* && "$value" != *'\\'* && "$value" != *'
[[ "$PORTAINER_URL" =~ ^https://[^[:space:]]+$ ]] || die "PORTAINER_URL doit utiliser HTTPS."
PORTAINER_URL="${PORTAINER_URL%/}"
[[ "$ENDPOINT_ID" =~ ^[0-9]+$ ]] || die "ENDPOINT_ID doit être numérique."
[[ "$SERVICES" =~ ^(jellyfin|navidrome|audiobookshelf|kavita)(,(jellyfin|navidrome|audiobookshelf|kavita))*$ ]] || die "Liste de services invalide."
[[ "$PUID" =~ ^[0-9]+$ && "$PGID" =~ ^[0-9]+$ ]] || die "PUID/PGID invalides."
[[ "$TZ" =~ ^[A-Za-z0-9_+/-]+$ ]] || die "Fuseau horaire invalide."
[[ -z "$CA_CERT" || -r "$CA_CERT" ]] || die "Certificat CA absent ou illisible."
command -v python3 >/dev/null 2>&1 || die "python3 est requis."

for service in ${SERVICES//,/ }; do
  case "$service" in
    jellyfin) value="$JELLYFIN_MEDIA_DIR" ;;
    navidrome) value="$NAVIDROME_MUSIC_DIR" ;;
    audiobookshelf) value="$AUDIOBOOKSHELF_LIBRARY_DIR" ;;
    kavita) value="$KAVITA_LIBRARY_DIR" ;;
  esac
  [[ -n "$value" && -d "$value" ]] || die "Le stockage de $service est absent ou non monté : $value"
done

if [[ -n "$BIND_ADDRESS" ]]; then
  python3 - "$BIND_ADDRESS" <<'PY'
import ipaddress, sys
try:
    ip = ipaddress.ip_address(sys.argv[1])
    if ip.version != 4 or ip.is_unspecified or ip.is_multicast or ip.is_loopback:
        raise ValueError()
except ValueError:
    raise SystemExit("BIND_ADDRESS doit être une IPv4 LAN utilisable ou vide.")
PY
  command -v ip >/dev/null 2>&1 || die "iproute2 est requis pour vérifier l'adresse fournie."
  ip -o -4 addr show | awk '{split($4,a,"/"); print a[1]}' | grep -Fxq "$BIND_ADDRESS" || die "$BIND_ADDRESS n'est pas attribuée à cette VM."
fi

env_content="$(printf 'JELLYFIN_MEDIA_DIR="%s"\nNAVIDROME_MUSIC_DIR="%s"\nAUDIOBOOKSHELF_LIBRARY_DIR="%s"\nKAVITA_LIBRARY_DIR="%s"\nDATA_DIR=%s\nBIND_ADDRESS=%s\nPUID=%s\nPGID=%s\nTZ=%s\nJELLYFIN_IMAGE=jellyfin/jellyfin:12.4\nNAVIDROME_IMAGE=navidrome/navidrome:0.65.0\nAUDIOBOOKSHELF_IMAGE=ghcr.io/advplyr/audiobookshelf:2.39.0\nKAVITA_IMAGE=ghcr.io/kareadita/kavita:0.9.2\n' "$JELLYFIN_MEDIA_DIR" "$NAVIDROME_MUSIC_DIR" "$AUDIOBOOKSHELF_LIBRARY_DIR" "$KAVITA_LIBRARY_DIR" "$DATA_DIR" "$BIND_ADDRESS" "$PUID" "$PGID" "$TZ")"
config_content=""
for key in PORTAINER_URL ENDPOINT_ID CA_CERT JELLYFIN_MEDIA_DIR NAVIDROME_MUSIC_DIR AUDIOBOOKSHELF_LIBRARY_DIR KAVITA_LIBRARY_DIR DATA_DIR BIND_ADDRESS PUID PGID TZ API_KEY_FILE; do
  value="${!key:-}"
  printf -v quoted '%q' "$value"
  config_content+="$key=$quoted"$'\n'
done

preflight_target() {
  local target="$1" content="$2"
  if [[ -e "$target" ]] && ! cmp -s <(printf '%s' "$content") "$target" && (( FORCE_CONFIG == 0 )); then
    die "$target existe et diffère. Utiliser --force-config après sauvegarde."
  fi
}
preflight_target "$DATA_DIR/.env" "$env_content"
preflight_target "$CONFIG_FILE" "$config_content"
for service in ${SERVICES//,/ }; do
  target_file="$DATA_DIR/stacks/$service/compose.yaml"
  source_file="$SCRIPT_DIR/stacks/$service/compose.yaml"
  [[ -r "$source_file" ]] || die "Compose source absent : $source_file"
  if [[ -e "$target_file" ]] && ! cmp -s "$source_file" "$target_file" && (( FORCE_CONFIG == 0 )); then
    die "$target_file diffère du dépôt. Utiliser --force-config après vérification."
  fi
  case "$service" in
    jellyfin) dirs=("$DATA_DIR/jellyfin/config" "$DATA_DIR/jellyfin/cache") ;;
    navidrome) dirs=("$DATA_DIR/navidrome") ;;
    audiobookshelf) dirs=("$DATA_DIR/audiobookshelf/config" "$DATA_DIR/audiobookshelf/metadata") ;;
    kavita) dirs=("$DATA_DIR/kavita") ;;
  esac
  for dir in "${dirs[@]}"; do
    [[ ! -e "$dir" || -d "$dir" ]] || die "$dir existe mais n'est pas un dossier."
  done
done

write_file() {
  local target="$1" content="$2" mode="$3" force="$4" tmp backup
  if [[ -e "$target" ]] && cmp -s <(printf '%s' "$content") "$target"; then
    log "Configuration identique conservée : $target"
    return
  fi
  if [[ -e "$target" && "$force" != "1" ]]; then
    die "$target existe et diffère. Utiliser --force-config après sauvegarde."
  fi
  if [[ -e "$target" ]]; then
    backup="$target.$(date +%Y%m%d-%H%M%S)-$$.bak"
    cp -a "$target" "$backup"
    log "Sauvegarde créée : $backup"
  fi
  tmp="$(mktemp "$(dirname "$target")/.tmp.XXXXXX")"
  printf '%s' "$content" > "$tmp"
  chmod "$mode" "$tmp"
  mv -f "$tmp" "$target"
}

install -d -m 0700 "$PROFILE_STATE_DIR"
install -d -m 0750 "$DATA_DIR" "$DATA_DIR/stacks"
for service in ${SERVICES//,/ }; do
  install -d -m 0750 "$DATA_DIR/stacks/$service"
  case "$service" in
    jellyfin) dirs=("$DATA_DIR/jellyfin/config" "$DATA_DIR/jellyfin/cache") ;;
    navidrome) dirs=("$DATA_DIR/navidrome") ;;
    audiobookshelf) dirs=("$DATA_DIR/audiobookshelf/config" "$DATA_DIR/audiobookshelf/metadata") ;;
    kavita) dirs=("$DATA_DIR/kavita") ;;
  esac
  for dir in "${dirs[@]}"; do install -d -m 0750 -o "$PUID" -g "$PGID" "$dir"; done
done

write_file "$DATA_DIR/.env" "$env_content" 0640 "$FORCE_CONFIG"
for service in ${SERVICES//,/ }; do
  source_file="$SCRIPT_DIR/stacks/$service/compose.yaml"
  target_file="$DATA_DIR/stacks/$service/compose.yaml"
  if [[ -e "$target_file" ]] && cmp -s "$source_file" "$target_file"; then
    log "Compose identique conservé : $target_file"
  else
    if [[ -e "$target_file" ]]; then
      backup="$target_file.$(date +%Y%m%d-%H%M%S)-$$.bak"
      cp -a "$target_file" "$backup"
      log "Ancien Compose sauvegardé : $backup"
    fi
    install -m 0640 "$source_file" "$target_file"
  fi
done
write_file "$CONFIG_FILE" "$config_content" 0600 "$FORCE_CONFIG"
chmod 0750 "$PROFILE_STATE_DIR" "$DATA_DIR"
log "Préparation locale terminée. Aucun conteneur n'a été créé ou supprimé."
* ]] || die "$key contient un caractère non pris en charge (retour à la ligne, guillemet, antislash ou dollar)."
  fi
done
[[ "$PORTAINER_URL" =~ ^https://[^[:space:]]+$ ]] || die "PORTAINER_URL doit utiliser HTTPS."
PORTAINER_URL="${PORTAINER_URL%/}"
[[ "$ENDPOINT_ID" =~ ^[0-9]+$ ]] || die "ENDPOINT_ID doit être numérique."
[[ "$SERVICES" =~ ^(jellyfin|navidrome|audiobookshelf|kavita)(,(jellyfin|navidrome|audiobookshelf|kavita))*$ ]] || die "Liste de services invalide."
[[ "$PUID" =~ ^[0-9]+$ && "$PGID" =~ ^[0-9]+$ ]] || die "PUID/PGID invalides."
[[ "$TZ" =~ ^[A-Za-z0-9_+/-]+$ ]] || die "Fuseau horaire invalide."
[[ -z "$CA_CERT" || -r "$CA_CERT" ]] || die "Certificat CA absent ou illisible."
command -v python3 >/dev/null 2>&1 || die "python3 est requis."

for service in ${SERVICES//,/ }; do
  case "$service" in
    jellyfin) value="$JELLYFIN_MEDIA_DIR" ;;
    navidrome) value="$NAVIDROME_MUSIC_DIR" ;;
    audiobookshelf) value="$AUDIOBOOKSHELF_LIBRARY_DIR" ;;
    kavita) value="$KAVITA_LIBRARY_DIR" ;;
  esac
  [[ -n "$value" && -d "$value" ]] || die "Le stockage de $service est absent ou non monté : $value"
done

if [[ -n "$BIND_ADDRESS" ]]; then
  python3 - "$BIND_ADDRESS" <<'PY'
import ipaddress, sys
try:
    ip = ipaddress.ip_address(sys.argv[1])
    if ip.version != 4 or ip.is_unspecified or ip.is_multicast or ip.is_loopback:
        raise ValueError()
except ValueError:
    raise SystemExit("BIND_ADDRESS doit être une IPv4 LAN utilisable ou vide.")
PY
  command -v ip >/dev/null 2>&1 || die "iproute2 est requis pour vérifier l'adresse fournie."
  ip -o -4 addr show | awk '{split($4,a,"/"); print a[1]}' | grep -Fxq "$BIND_ADDRESS" || die "$BIND_ADDRESS n'est pas attribuée à cette VM."
fi

env_content="$(printf 'JELLYFIN_MEDIA_DIR="%s"\nNAVIDROME_MUSIC_DIR="%s"\nAUDIOBOOKSHELF_LIBRARY_DIR="%s"\nKAVITA_LIBRARY_DIR="%s"\nDATA_DIR=%s\nBIND_ADDRESS=%s\nPUID=%s\nPGID=%s\nTZ=%s\nJELLYFIN_IMAGE=jellyfin/jellyfin:12.4\nNAVIDROME_IMAGE=navidrome/navidrome:0.65.0\nAUDIOBOOKSHELF_IMAGE=ghcr.io/advplyr/audiobookshelf:2.39.0\nKAVITA_IMAGE=ghcr.io/kareadita/kavita:0.9.2\n' "$JELLYFIN_MEDIA_DIR" "$NAVIDROME_MUSIC_DIR" "$AUDIOBOOKSHELF_LIBRARY_DIR" "$KAVITA_LIBRARY_DIR" "$DATA_DIR" "$BIND_ADDRESS" "$PUID" "$PGID" "$TZ")"
config_content=""
for key in PORTAINER_URL ENDPOINT_ID CA_CERT JELLYFIN_MEDIA_DIR NAVIDROME_MUSIC_DIR AUDIOBOOKSHELF_LIBRARY_DIR KAVITA_LIBRARY_DIR DATA_DIR BIND_ADDRESS PUID PGID TZ API_KEY_FILE; do
  value="${!key:-}"
  printf -v quoted '%q' "$value"
  config_content+="$key=$quoted"$'\n'
done

preflight_target() {
  local target="$1" content="$2"
  if [[ -e "$target" ]] && ! cmp -s <(printf '%s' "$content") "$target" && (( FORCE_CONFIG == 0 )); then
    die "$target existe et diffère. Utiliser --force-config après sauvegarde."
  fi
}
preflight_target "$DATA_DIR/.env" "$env_content"
preflight_target "$CONFIG_FILE" "$config_content"
for service in ${SERVICES//,/ }; do
  target_file="$DATA_DIR/stacks/$service/compose.yaml"
  source_file="$SCRIPT_DIR/stacks/$service/compose.yaml"
  [[ -r "$source_file" ]] || die "Compose source absent : $source_file"
  if [[ -e "$target_file" ]] && ! cmp -s "$source_file" "$target_file" && (( FORCE_CONFIG == 0 )); then
    die "$target_file diffère du dépôt. Utiliser --force-config après vérification."
  fi
  case "$service" in
    jellyfin) dirs=("$DATA_DIR/jellyfin/config" "$DATA_DIR/jellyfin/cache") ;;
    navidrome) dirs=("$DATA_DIR/navidrome") ;;
    audiobookshelf) dirs=("$DATA_DIR/audiobookshelf/config" "$DATA_DIR/audiobookshelf/metadata") ;;
    kavita) dirs=("$DATA_DIR/kavita") ;;
  esac
  for dir in "${dirs[@]}"; do
    [[ ! -e "$dir" || -d "$dir" ]] || die "$dir existe mais n'est pas un dossier."
  done
done

write_file() {
  local target="$1" content="$2" mode="$3" force="$4" tmp backup
  if [[ -e "$target" ]] && cmp -s <(printf '%s' "$content") "$target"; then
    log "Configuration identique conservée : $target"
    return
  fi
  if [[ -e "$target" && "$force" != "1" ]]; then
    die "$target existe et diffère. Utiliser --force-config après sauvegarde."
  fi
  if [[ -e "$target" ]]; then
    backup="$target.$(date +%Y%m%d-%H%M%S)-$$.bak"
    cp -a "$target" "$backup"
    log "Sauvegarde créée : $backup"
  fi
  tmp="$(mktemp "$(dirname "$target")/.tmp.XXXXXX")"
  printf '%s' "$content" > "$tmp"
  chmod "$mode" "$tmp"
  mv -f "$tmp" "$target"
}

install -d -m 0700 "$PROFILE_STATE_DIR"
install -d -m 0750 "$DATA_DIR" "$DATA_DIR/stacks"
for service in ${SERVICES//,/ }; do
  install -d -m 0750 "$DATA_DIR/stacks/$service"
  case "$service" in
    jellyfin) dirs=("$DATA_DIR/jellyfin/config" "$DATA_DIR/jellyfin/cache") ;;
    navidrome) dirs=("$DATA_DIR/navidrome") ;;
    audiobookshelf) dirs=("$DATA_DIR/audiobookshelf/config" "$DATA_DIR/audiobookshelf/metadata") ;;
    kavita) dirs=("$DATA_DIR/kavita") ;;
  esac
  for dir in "${dirs[@]}"; do install -d -m 0750 -o "$PUID" -g "$PGID" "$dir"; done
done

write_file "$DATA_DIR/.env" "$env_content" 0640 "$FORCE_CONFIG"
for service in ${SERVICES//,/ }; do
  source_file="$SCRIPT_DIR/stacks/$service/compose.yaml"
  target_file="$DATA_DIR/stacks/$service/compose.yaml"
  if [[ -e "$target_file" ]] && cmp -s "$source_file" "$target_file"; then
    log "Compose identique conservé : $target_file"
  else
    if [[ -e "$target_file" ]]; then
      backup="$target_file.$(date +%Y%m%d-%H%M%S)-$$.bak"
      cp -a "$target_file" "$backup"
      log "Ancien Compose sauvegardé : $backup"
    fi
    install -m 0640 "$source_file" "$target_file"
  fi
done
write_file "$CONFIG_FILE" "$config_content" 0600 "$FORCE_CONFIG"
chmod 0750 "$PROFILE_STATE_DIR" "$DATA_DIR"
log "Préparation locale terminée. Aucun conteneur n'a été créé ou supprimé."
