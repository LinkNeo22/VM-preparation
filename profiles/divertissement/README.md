# Profil Divertissement

Prépare des services multimédias sur Debian 12/13 avec **une stack Portainer indépendante par service**. Jellyfin, Navidrome, Audiobookshelf et Kavita peuvent être déployés, mis à jour, arrêtés ou supprimés séparément. Le script prépare les fichiers ; il ne déploie aucun conteneur.

## Services et stacks

| Stack Portainer | Usage | Port TCP | Dossier média |
|---|---|---:|---|
| `divertissement-jellyfin` | Films et séries | 8096 | `Films/`, `Series/` |
| `divertissement-navidrome` | Musique | 4533 | `Musique/` |
| `divertissement-audiobookshelf` | Livres audio et podcasts | 13378 | `Livres-audio/` |
| `divertissement-kavita` | Mangas, BD et livres numériques | 5000 | `Mangas/` |

## Prérequis

- Debian 12 ou 13 ; Docker Engine et plugin Docker Compose V2 déjà installés.
- Portainer Server relié à l'endpoint Docker cible. Un Agent seul ne fournit pas l'interface Portainer.
- Accès Internet depuis l'hôte Docker et stockage suffisant.
- Les ports publiés ne doivent pas déjà être utilisés.

## Préparation

Depuis la racine du dépôt :

```bash
cd profiles/divertissement
sudo bash install.sh
sudo bash install.sh --services jellyfin,navidrome
sudo bash install.sh --services jellyfin,navidrome,audiobookshelf,kavita --media-dir /mnt/medias
```

Options : `--services LIST`, `--media-dir PATH`, `--data-dir PATH`, `--bind IPv4`, `--dry-run`, `--check`, `--force`, `--list-services`, `--version`, `--help`.

Le script prépare les définitions de stack sélectionnées dans :

```text
/opt/homelab/divertissement/
├── .env
└── stacks/
    ├── jellyfin/compose.yaml
    ├── navidrome/compose.yaml
    ├── audiobookshelf/compose.yaml
    └── kavita/compose.yaml
```

Les dossiers de données persistantes restent dans `/opt/homelab/divertissement/<service>/`. Les médias sont sous `/srv/media` par défaut. Les dossiers de configuration des services sont créés uniquement pour les services sélectionnés.

Un fichier `.env` existant est conservé sans modification. Un Compose existant n'est jamais remplacé sans `--force` ; une copie horodatée est alors créée. Les données et médias ne sont jamais supprimés.

## Déploiement Portainer : une stack à la fois

Pour chaque service sélectionné :

1. Ouvrir Portainer et sélectionner l'endpoint Docker de cette VM.
2. Aller dans **Stacks > Add stack** et donner le nom correspondant, par exemple `divertissement-jellyfin`.
3. Dans **Web editor**, coller le contenu du fichier `/opt/homelab/divertissement/stacks/jellyfin/compose.yaml`.
4. Dans **Environment variables**, recopier les variables utiles depuis `/opt/homelab/divertissement/.env`. Conserver les valeurs des chemins, de l'adresse LAN, de PUID/PGID et du fuseau horaire ; ajouter la variable d'image propre au service.
5. Déployer, puis recommencer avec le service suivant.

Variables d'image :
- Jellyfin : `JELLYFIN_IMAGE`
- Navidrome : `NAVIDROME_IMAGE`
- Audiobookshelf : `AUDIOBOOKSHELF_IMAGE`
- Kavita : `KAVITA_IMAGE`

Chaque stack possède son propre cycle de vie Portainer. Une modification ou suppression de stack ne doit pas impacter les autres. Ne pas utiliser un même nom de stack pour plusieurs services.

Les tags fournis sont des versions de référence explicites, pas une garantie de dernière version. Vérifier les tags publiés avant déploiement et mise à jour ; éviter `latest` pour une exploitation stable.

## Réseau et sécurité

L'adresse IPv4 détectée ou fournie avec `--bind` est utilisée pour publier les ports sur le LAN. Le script ne modifie pas le pare-feu. Restreindre les ports au sous-réseau LAN et ne pas les rediriger depuis Internet.

| Service | URL LAN |
|---|---|
| Jellyfin | `http://IP_LAN_VM:8096` |
| Navidrome | `http://IP_LAN_VM:4533` |
| Audiobookshelf | `http://IP_LAN_VM:13378` |
| Kavita | `http://IP_LAN_VM:5000` |

Les bibliothèques médias sont montées en lecture seule. Pour un accès distant, privilégier un VPN ou un reverse proxy HTTPS correctement sécurisé.

## Vérification

Après le déploiement des stacks :

```bash
sudo bash check.sh --data-dir /opt/homelab/divertissement --services jellyfin
sudo bash check.sh --data-dir /opt/homelab/divertissement --services jellyfin,navidrome
```

Le contrôle vérifie les conteneurs et leurs réponses HTTP. Il s'exécute depuis la VM et ne remplace pas un test depuis un autre appareil du LAN.

## Sauvegarde, mise à jour et suppression

Sauvegarder les configurations et le fichier `.env` (à protéger) avant toute mise à jour. Mettre à jour chaque stack indépendamment depuis Portainer, avec un tag d'image validé. Pour retirer un service, arrêter puis supprimer uniquement sa stack dans Portainer ; conserver son dossier de données tant qu'une suppression n'a pas été décidée et sauvegardée.

Exemple de sauvegarde :

```bash
sudo tar --xattrs --acls -czf divertissement-config-$(date +%F).tar.gz \
  /opt/homelab/divertissement
```

Le journal de préparation se trouve dans `/var/log/profile-divertissement.log`.

## Limites

L'accélération matérielle, NFS, pare-feu, DNS, VPN, TLS et reverse proxy ne sont pas configurés automatiquement. L'accès LAN doit être validé depuis un autre appareil. Les versions d'images sont à maintenir manuellement.
