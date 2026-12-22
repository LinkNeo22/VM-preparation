# Profil Divertissement

Prépare des services multimédias sur Debian 12/13 avec **une stack Portainer indépendante par service**. Jellyfin, Navidrome, Audiobookshelf et Kavita peuvent être déployés, mis à jour, arrêtés ou supprimés séparément. Le script prépare les fichiers ; il ne déploie aucun conteneur.

## Services

| Stack Portainer | Usage | Port TCP | Répertoire média |
|---|---|---:|---|
| `divertissement-jellyfin` | Films et séries | 8096 | `Films/`, `Series/` |
| `divertissement-navidrome` | Musique | 4533 | `Musique/` |
| `divertissement-audiobookshelf` | Livres audio et podcasts | 13378 | `Livres-audio/`, `Podcasts/` |
| `divertissement-kavita` | Mangas, BD et livres numériques | 5000 | `Mangas/`, `BD/`, `Livres-numeriques/` |

## Prérequis

- Debian 12 ou 13 ; Docker Engine installé et daemon actif.
- Portainer Server relié à l'endpoint Docker cible ; un Agent seul n'est pas l'interface de gestion.
- `bash`, `iproute2`, `python3`, `getent` et accès Internet pour télécharger les images.
- Une adresse IPv4 LAN fixe ou réservée par DHCP, réellement attribuée à cette VM.
- Stockage suffisant et ports 8096, 4533, 13378 et 5000 disponibles selon les services choisis.

Docker Compose V2 sur l'hôte n'est pas requis pour la préparation : Portainer effectue le déploiement des stacks.

## Préparation

Depuis la racine du dépôt :

```bash
cd profiles/divertissement
sudo bash install.sh
sudo bash install.sh --services jellyfin,navidrome
sudo bash install.sh --services jellyfin,navidrome,audiobookshelf,kavita --media-dir /mnt/medias
sudo bash install.sh --services jellyfin --bind 192.168.1.20
```

Options : `--services LIST`, `--media-dir PATH`, `--data-dir PATH`, `--bind IPv4`, `--dry-run`, `--check`, `--force`, `--list-services`, `--version`, `--help`.

Le mode `--dry-run` n'exige ni Docker ni daemon actif et ne modifie rien. Pour un lancement normal, le script vérifie que Docker répond et que l'adresse IPv4 fournie/détectée appartient bien à la VM.

Arborescence préparée :

```text
/opt/homelab/divertissement/
├── .env
└── stacks/
    ├── jellyfin/compose.yaml
    ├── navidrome/compose.yaml
    ├── audiobookshelf/compose.yaml
    └── kavita/compose.yaml
```

Les données persistantes sont dans `/opt/homelab/divertissement/<service>/`. Les médias sont sous `/srv/media` par défaut. Les dossiers de configuration sont créés uniquement pour les services sélectionnés.

## Idempotence et protection des données

- Si un Compose existant est identique à la source, il est conservé sans réécriture.
- Si un Compose existe et diffère, le script s'arrête sans le modifier. Ajouter `--force` pour autoriser son remplacement ; une sauvegarde horodatée unique est alors créée.
- Le fichier `.env` existant n'est jamais écrasé automatiquement.
- Aucun `chown -R`, aucune suppression de données ou de médias n'est effectué.
- Le script vérifie les destinations Compose avant de commencer les modifications.

## Déploiement Portainer : une stack à la fois

Pour chaque service sélectionné :

1. Ouvrir Portainer et sélectionner l'endpoint Docker de cette VM.
2. Aller dans **Stacks > Add stack** et donner le nom correspondant, par exemple `divertissement-jellyfin`.
3. Dans **Web editor**, coller le contenu de `/opt/homelab/divertissement/stacks/jellyfin/compose.yaml`.
4. Dans **Environment variables**, saisir les variables de cette stack. Le fichier `.env` présent sur la VM n'est **pas importé automatiquement** par le Web editor Portainer.
5. Renseigner obligatoirement `BIND_ADDRESS` avec l'IPv4 LAN de la VM. Ne pas utiliser `0.0.0.0`. Ajouter les variables de chemins et la variable d'image propre au service.
6. Déployer, puis recommencer avec le service suivant.

Variables communes recommandées dans chaque stack :

| Variable | Valeur |
|---|---|
| `MEDIA_DIR` | `/srv/media` (ou le chemin passé avec `--media-dir`) |
| `DATA_DIR` | `/opt/homelab/divertissement` (ou le chemin passé avec `--data-dir`) |
| `BIND_ADDRESS` | IPv4 LAN réellement attribuée à la VM |
| `PUID` / `PGID` | UID/GID de l'utilisateur propriétaire des fichiers (par défaut : 65534/65534, utilisateur système nobody sur Debian) |
| `TZ` | `Europe/Paris` |

Variable d'image propre à chaque stack : `JELLYFIN_IMAGE`, `NAVIDROME_IMAGE`, `AUDIOBOOKSHELF_IMAGE` ou `KAVITA_IMAGE`. Les tags fournis sont des versions de référence explicites ; vérifier les versions publiées avant une mise à jour et éviter `latest` en exploitation stable.

## Permissions des fichiers

Le script utilise les UID/GID de l'utilisateur ayant invoqué sudo, ou 1000/1000 si aucun UID/GID sudo n'est disponible. Il vérifie qu'un utilisateur et un groupe correspondants existent localement. Vérifier que cet utilisateur peut lire les médias et que les dossiers de données lui sont accessibles. Les bibliothèques médias sont montées en lecture seule. Les permissions des partages réseau (NFS/SMB) doivent être gérées séparément.

## Réseau et sécurité

Les ports Compose sont liés explicitement à `BIND_ADDRESS`. Si cette variable est absente dans Portainer, Compose échoue volontairement au lieu d'écouter sur toutes les interfaces. Le script ne configure pas le pare-feu.

Autoriser uniquement les ports nécessaires depuis le sous-réseau LAN de confiance. Ne pas créer de redirection entrante depuis Internet. Pour un accès distant, privilégier un VPN ou un reverse proxy HTTPS correctement sécurisé.

| Service | URL LAN |
|---|---|
| Jellyfin | `http://IP_LAN_VM:8096` |
| Navidrome | `http://IP_LAN_VM:4533` |
| Audiobookshelf | `http://IP_LAN_VM:13378` |
| Kavita | `http://IP_LAN_VM:5000` |

## Vérification

Après le déploiement :

```bash
sudo bash check.sh --data-dir /opt/homelab/divertissement --services jellyfin
sudo bash check.sh --data-dir /opt/homelab/divertissement --services jellyfin,navidrome --wait 45
```

Le contrôle vérifie que Docker répond, que les conteneurs sont démarrés et qu'ils retournent un statut HTTP 2xx/3xx sur la VM. Il ne remplace pas un test depuis un autre appareil du LAN ni une vérification fonctionnelle dans chaque application.

## Sauvegarde, mise à jour et suppression

Sauvegarder les configurations et le fichier `.env` (qui contient les paramètres locaux) avant toute mise à jour. Mettre à jour chaque stack indépendamment depuis Portainer avec un tag d'image validé. Pour retirer un service, arrêter puis supprimer uniquement sa stack dans Portainer ; conserver son dossier de données tant qu'une suppression n'a pas été décidée et sauvegardée.

```bash
sudo tar --xattrs --acls -czf divertissement-config-$(date +%F).tar.gz \
  /opt/homelab/divertissement
```

Le journal de préparation se trouve dans `/var/log/profile-divertissement.log`.

## Limites

L'accélération matérielle GPU, NFS/SMB, pare-feu, DNS, VPN, TLS et reverse proxy ne sont pas configurés automatiquement. Les conflits de ports et l'accès LAN doivent être vérifiés sur la VM. Les versions d'images sont à maintenir manuellement.
