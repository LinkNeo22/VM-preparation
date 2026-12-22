# Profil Divertissement

Déploie des applications multimédias sur Debian 12/13 avec Docker Compose.

| Service | Usage | Port hôte |
|---|---|---:|
| Jellyfin | Films et séries | 8096 |
| Navidrome | Musique | 4533 |
| Audiobookshelf | Livres audio et podcasts | 13378 |
| Kavita | Mangas, BD et livres numériques | 5000 |

Jellyfin est sélectionné par défaut ; les autres services sont optionnels.

## Prérequis
- Debian 12 ou 13.
- Docker Engine actif et plugin Docker Compose V2, installés via le profil standard.
- Accès Internet pour récupérer les images.
- Stockage disponible pour médias et métadonnées.
- Jellyfin tourne avec UID/GID 1000:1000 ; ses médias doivent être lisibles par cet utilisateur.

## Installation
\`\`\`bash
cd profiles/divertissement
sudo bash install.sh
sudo bash install.sh --services jellyfin,navidrome,audiobookshelf,kavita
sudo bash install.sh --services jellyfin,navidrome --media-dir /mnt/medias --bind 127.0.0.1
\`\`\`
Options : \`--services LIST\`, \`--media-dir PATH\`, \`--data-dir PATH\`, \`--bind IP\`, \`--dry-run\`, \`--check\`, \`--list-services\`, \`--version\`, \`--help\`.

## Dossiers et données
Médias : \`/srv/media/Films\`, \`Series\`, \`Musique\`, \`Livres-audio\`, \`Mangas\`.
Configurations et Compose : \`/opt/homelab/divertissement/\`.
Journal : \`/var/log/profile-divertissement.log\`.

Les médias sont montés en lecture seule. Les configurations existantes \`.env\` et \`compose.yaml\` sont sauvegardées avant remplacement ; aucun média n'est déplacé ou supprimé.

## Réseau et sécurité
Par défaut, les ports sont liés à \`127.0.0.1\`, accessibles depuis la VM uniquement (pratique pour un reverse proxy local). Pour un accès LAN direct, choisir \`--bind 0.0.0.0\` puis limiter l'accès avec le pare-feu. Ne pas exposer les interfaces directement sur Internet ; utiliser HTTPS et un reverse proxy.

URLs locales : Jellyfin \`http://127.0.0.1:8096\`, Navidrome \`:4533\`, Audiobookshelf \`:13378\`, Kavita \`:5000\`.

## Exploitation
\`\`\`bash
cd /opt/homelab/divertissement
sudo docker compose ps
sudo docker compose logs -f
sudo docker compose pull
sudo docker compose up -d
sudo docker compose down
\`\`\`

## Sauvegarde et limites
Sauvegarder le dossier de données (notamment \`.env\` et les configurations) ainsi que les médias séparément. Pour restaurer : arrêter Compose, restaurer les fichiers, vérifier chemins et permissions puis relancer \`docker compose up -d\`.

Les images utilisent \`latest\` : épingler des versions validées pour une exploitation stable. Le script ne configure ni accélération GPU, NFS, pare-feu, DNS, VPN, TLS ou reverse proxy. Les comptes et assistants de première configuration sont à réaliser dans chaque application.
