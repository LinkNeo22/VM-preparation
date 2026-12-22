#!/usr/bin/env bash
set -Eeuo pipefail
VERSION=1.0.0
MEDIA_DIR=/srv/media
DATA_DIR=/opt/homelab/divertissement
BIND_ADDRESS=127.0.0.1
SERVICES=jellyfin
DRY_RUN=0
CHECK=0
usage(){ echo "Usage: sudo bash install.sh [--services jellyfin,navidrome,audiobookshelf,kavita] [--media-dir PATH] [--data-dir PATH] [--bind IP] [--dry-run] [--check] [--help]"; }
while (($#)); do
 case "$1" in
  --services) SERVICES="$2"; shift 2;;
  --media-dir) MEDIA_DIR="$2"; shift 2;;
  --data-dir) DATA_DIR="$2"; shift 2;;
  --bind) BIND_ADDRESS="$2"; shift 2;;
  --dry-run) DRY_RUN=1; shift;;
  --check) CHECK=1; shift;;
  --list-services) echo "jellyfin navidrome audiobookshelf kavita"; exit 0;;
  --version) echo "$VERSION"; exit 0;;
  -h|--help) usage; exit 0;;
  *) echo "Option inconnue: $1"; exit 2;;
 esac
done
case "$SERVICES" in *[!a-z,]*|,*|*,|*,,*) echo "Liste de services invalide"; exit 2;; esac
[[ "$SERVICES" =~ ^(jellyfin|navidrome|audiobookshelf|kavita)(,(jellyfin|navidrome|audiobookshelf|kavita))*$ ]] || { echo "Services invalides"; exit 2; }
[[ "$MEDIA_DIR" = /* && "$DATA_DIR" = /* ]] || { echo "Chemins absolus requis"; exit 2; }
[[ "$BIND_ADDRESS" =~ ^[0-9a-fA-F:.]+$ ]] || { echo "Adresse IP invalide"; exit 2; }
command -v docker >/dev/null 2>&1 && docker compose version >/dev/null 2>&1 || { echo "Docker Engine et Compose V2 requis (profil standard)."; exit 1; }
if [[ "$CHECK" -eq 1 ]]; then
 [[ -f "$DATA_DIR/compose.yaml" ]] || { echo "Déploiement introuvable"; exit 1; }
 (cd "$DATA_DIR" && docker compose config --quiet)
 echo "Configuration Compose valide."; exit 0
fi
[[ "$EUID" -eq 0 ]] || { echo "Exécuter avec sudo."; exit 1; }
if [[ "$DRY_RUN" -eq 1 ]]; then echo "DRY-RUN: services=$SERVICES médias=$MEDIA_DIR données=$DATA_DIR bind=$BIND_ADDRESS"; exit 0; fi
install -d -m 0755 "$MEDIA_DIR/Films" "$MEDIA_DIR/Series" "$MEDIA_DIR/Musique" "$MEDIA_DIR/Livres-audio" "$MEDIA_DIR/Mangas"
install -d -m 0750 "$DATA_DIR"
LOG=/var/log/profile-divertissement.log
touch "$LOG"; chmod 0600 "$LOG"
exec > >(tee -a "$LOG") 2>&1
for f in .env compose.yaml; do
 if [[ -e "$DATA_DIR/$f" ]]; then cp -a "$DATA_DIR/$f" "$DATA_DIR/$f.$(date +%Y%m%d-%H%M%S).bak"; fi
done
cat > "$DATA_DIR/.env" <<EOF
MEDIA_DIR=$MEDIA_DIR
DATA_DIR=$DATA_DIR
BIND_ADDRESS=$BIND_ADDRESS
TZ=Europe/Paris
EOF
chmod 0640 "$DATA_DIR/.env"
cat > "$DATA_DIR/compose.yaml" <<'EOF'
name: homelab-divertissement
services:
  jellyfin:
    image: jellyfin/jellyfin:latest
    container_name: jellyfin
    profiles: [jellyfin]
    user: "1000:1000"
    environment: [TZ=$TZ]
    volumes:
      - $DATA_DIR/jellyfin/config:/config
      - $DATA_DIR/jellyfin/cache:/cache
      - $MEDIA_DIR:/media:ro
    ports: ["$BIND_ADDRESS:8096:8096"]
    restart: unless-stopped
  navidrome:
    image: deluan/navidrome:latest
    container_name: navidrome
    profiles: [navidrome]
    environment:
      ND_MUSICFOLDER: /music
      ND_DATAFOLDER: /data
      TZ: $TZ
    volumes:
      - $DATA_DIR/navidrome:/data
      - $MEDIA_DIR/Musique:/music:ro
    ports: ["$BIND_ADDRESS:4533:4533"]
    restart: unless-stopped
  audiobookshelf:
    image: ghcr.io/advplyr/audiobookshelf:latest
    container_name: audiobookshelf
    profiles: [audiobookshelf]
    environment: [TZ=$TZ]
    volumes:
      - $MEDIA_DIR/Livres-audio:/audiobooks:ro
      - $DATA_DIR/audiobookshelf/config:/config
      - $DATA_DIR/audiobookshelf/metadata:/metadata
    ports: ["$BIND_ADDRESS:13378:80"]
    restart: unless-stopped
  kavita:
    image: jvmilazz0/kavita:latest
    container_name: kavita
    profiles: [kavita]
    environment: [TZ=$TZ]
    volumes:
      - $MEDIA_DIR/Mangas:/manga:ro
      - $DATA_DIR/kavita:/kavita/config
    ports: ["$BIND_ADDRESS:5000:5000"]
    restart: unless-stopped
EOF
for s in jellyfin navidrome audiobookshelf kavita; do
 case ",$SERVICES," in *,$s,*) install -d -m 0750 "$DATA_DIR/$s";; esac
done
cd "$DATA_DIR"
docker compose config --quiet
COMPOSE_PROFILES="$SERVICES" docker compose pull
COMPOSE_PROFILES="$SERVICES" docker compose up -d
echo "Profil Divertissement déployé: $SERVICES"
echo "Vérifier: cd '$DATA_DIR' && COMPOSE_PROFILES='$SERVICES' docker compose ps"
