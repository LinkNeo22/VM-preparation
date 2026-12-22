# Profil Divertissement

Déploie une sélection de services multimédias sur Debian 12/13 sous forme de stack Docker gérée par **Portainer**. Le script prépare les fichiers et les dossiers ; il ne déploie pas automatiquement les conteneurs.

## Services

| Service | Usage | Port TCP | Dossier média |
|---|---|---:|---|
| Jellyfin | Films et séries | 8096 | `Films/`, `Series/` |
| Navidrome | Musique | 4533 | `Musique/` |
| Audiobookshelf | Livres audio et podcasts | 13378 | `Livres-audio/` |
| Kavita | Mangas, BD et livres numériques | 5000 | `Mangas/` |

Jellyfin est le choix par défaut. Les autres services sont optionnels et sont activés via `COMPOSE_PROFILES`.

## Prérequis et compatibilité

- Debian 12 ou 13, architecture prise en charge par les images sélectionnées.
- Docker Engine et plugin Docker Compose V2 déjà installés.
- Portainer Server relié à l'endpoint Docker cible. Un Agent Portainer seul ne fournit pas l'interface de gestion : il doit être relié à un Portainer Server.
- Accès Internet depuis l'hôte Docker pour récupérer les images.
- Stockage disponible pour les médias, configurations et métadonnées.
- Les chemins des volumes sont des chemins de l'hôte Docker géré par Portainer.
- Aucun autre service ne doit déjà utiliser les ports publiés.

Le profil ne réinstalle pas Docker ou Portainer et ne modifie pas les stacks existantes. Il peut cohabiter avec les autres profils si les ports et chemins ne se chevauchent pas.

## Installation et préparation

Depuis la racine du dépôt :

```bash
cd profiles/divertissement
sudo bash install.sh
sudo bash install.sh --services jellyfin,navidrome
sudo bash install.sh --services jellyfin,navidrome,audiobookshelf,kavita --media-dir /mnt/medias
```

Options : `--services LIST`, `--media-dir PATH`, `--data-dir PATH`, `--bind IPv4`, `--dry-run`, `--check`, `--force`, `--list-services`, `--version`, `--help`.

L'adresse IPv4 source de la route par défaut est détectée si `--bind` n'est pas fourni. En présence de plusieurs interfaces ou d'une route particulière, fournir explicitement l'adresse IPv4 du LAN, par exemple `--bind 192.168.1.20`. Le script vérifie le format de l'adresse avant de créer les fichiers.

Le script prépare :
- les dossiers médias sous `/srv/media` (ou le chemin choisi) ;
- les dossiers persistants sous `/opt/homelab/divertissement` ;
- `compose.yaml` et `.env` ;
- les permissions des seuls dossiers de configuration créés pour les services sélectionnés.

Un fichier `.env` déjà présent est conservé sans modification. Un `compose.yaml` existant n'est jamais remplacé sans `--force` ; une copie horodatée est alors créée. Les médias et les données applicatives ne sont jamais supprimés.

## Déploiement dans Portainer

1. Ouvrir Portainer et sélectionner l'endpoint Docker correspondant à cette VM.
2. Aller dans **Stacks > Add stack > Web editor**.
3. Copier le contenu de `/opt/homelab/divertissement/compose.yaml` dans l'éditeur.
4. Dans **Environment variables**, renseigner les valeurs du fichier `/opt/homelab/divertissement/.env` : `MEDIA_DIR`, `DATA_DIR`, `BIND_ADDRESS`, `PUID`, `PGID`, `TZ`, `COMPOSE_PROFILES` et les quatre variables d'image.
5. Vérifier les chemins et les tags d'images, puis déployer la stack.

Pour activer plusieurs services, mettre par exemple `COMPOSE_PROFILES=jellyfin,navidrome`. Ne pas saisir de secrets applicatifs dans le Compose versionné. Les comptes et mots de passe initiaux se configurent dans les interfaces des applications.

Les tags par défaut du fichier `.env` sont des versions de référence explicites, pas une promesse qu'elles sont les dernières versions disponibles. Vérifier les tags publiés par les éditeurs avant un nouveau déploiement ou une mise à jour. Pour une exploitation stable, conserver des versions validées et ne pas remplacer automatiquement les tags par `latest`.

## Réseau et sécurité

Le profil vise un accès depuis le LAN : l'adresse IPv4 détectée ou fournie est utilisée pour publier les ports. Il ne modifie aucune règle de pare-feu. Vérifier que le pare-feu autorise uniquement le sous-réseau LAN concerné et que le routeur ne redirige pas ces ports depuis Internet.

| Service | URL depuis le LAN |
|---|---|
| Jellyfin | `http://IP_LAN_VM:8096` |
| Navidrome | `http://IP_LAN_VM:4533` |
| Audiobookshelf | `http://IP_LAN_VM:13378` |
| Kavita | `http://IP_LAN_VM:5000` |

Les médias sont montés en lecture seule. Les interfaces restent protégées par les mécanismes d'authentification propres à chaque application. Ne pas exposer directement ces interfaces sur Internet ; utiliser un VPN ou un reverse proxy HTTPS correctement sécurisé si un accès distant est souhaité.

## Vérification

Après le déploiement dans Portainer :

```bash
sudo bash profiles/divertissement/check.sh
# ou depuis le dossier du profil :
sudo bash check.sh --data-dir /opt/homelab/divertissement --services jellyfin,navidrome
```

Le contrôle vérifie que chaque conteneur sélectionné est en état `running`, puis qu'une réponse HTTP est reçue sur son port local. En cas d'échec, les dernières lignes du journal du conteneur sont affichées. Ce contrôle depuis la VM ne remplace pas un test depuis un autre appareil du LAN.

## Exploitation et mise à jour

- Consulter l'état, les journaux et les ressources dans Portainer.
- Pour une mise à jour, sauvegarder d'abord les données, modifier le tag d'image dans les variables de la stack, puis utiliser **Update the stack** et vérifier le résultat.
- Ne pas effectuer de mise à jour majeure sans consulter les notes de version de l'application.
- Le journal de préparation se trouve dans `/var/log/profile-divertissement.log`.

## Sauvegarde et restauration

Sauvegarder régulièrement, stack arrêtée si l'application l'exige :
- `/opt/homelab/divertissement/.env` (contient les paramètres locaux, à protéger) ;
- les sous-dossiers de configuration sous `/opt/homelab/divertissement/` ;
- les médias séparément, selon la politique de stockage du homelab.

Exemple de sauvegarde des configurations :

```bash
sudo tar --xattrs --acls -czf divertissement-config-$(date +%F).tar.gz \
  /opt/homelab/divertissement
```

Pour restaurer : arrêter la stack depuis Portainer, restaurer les dossiers et leurs propriétaires, vérifier les variables et chemins, puis redéployer la stack. Tester ensuite chaque application et l'accès aux bibliothèques.

## Désinstallation et retour arrière

Dans Portainer, arrêter puis supprimer la stack. **Ne pas supprimer les dossiers de données ni les médias** si les données doivent être conservées. La suppression des répertoires persistants est une opération distincte, destructive, à réaliser manuellement uniquement après sauvegarde et confirmation.

Pour revenir à une version précédente, restaurer les anciens tags d'image et les données correspondantes, puis redéployer la stack.

## Limites connues

- L'accélération matérielle Intel/AMD/NVIDIA n'est pas configurée automatiquement.
- Le profil ne configure ni NFS, ni pare-feu, ni DNS, ni VPN, ni TLS, ni reverse proxy.
- L'accès LAN doit être validé depuis un autre appareil du réseau.
- Les versions d'images doivent être maintenues et vérifiées manuellement.
