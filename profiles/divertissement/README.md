# Profil Divertissement

Version 2.6.0 — profil multimédia Debian 12/13. Par défaut, il prépare localement une stack Compose indépendante pour chaque service sélectionné, sans Portainer et sans démarrer les applications. Il peut aussi importer les stacks dans Portainer avec le moteur commun du dépôt, en mode différé ou en mode direct explicite. Chaque application importée reste visible et modifiable depuis l'interface Web Portainer.

Jellyfin est le seul service sélectionné par défaut. Navidrome, Audiobookshelf, Kavita, Immich et RomM sont optionnels et doivent être demandés explicitement avec `--services`. Le profil ne déploie jamais les six services dans un unique Compose. Il ne supprime aucune stack, aucun volume et aucune donnée. Retirer un service de `--services` ne l'arrête pas et ne le supprime pas : la stack déjà déployée reste active dans Portainer jusqu'à une action manuelle explicite.

## 1. Services

| Stack Portainer | Fonction | Port LAN/TCP | Bibliothèques |
|---|---|---:|---|
| divertissement-jellyfin | Films et séries | 8096 | Un ou plusieurs dossiers multimédias choisis à l'installation |
| divertissement-navidrome | Musique et streaming audio | 4533 | Un ou plusieurs dossiers musicaux choisis à l'installation |
| divertissement-audiobookshelf | Livres audio et podcasts | 13378 | Un ou plusieurs dossiers de bibliothèques choisis à l'installation |
| divertissement-kavita | Mangas, BD et livres numériques | 5000 | Un ou plusieurs dossiers de bibliothèques choisis à l'installation |
| divertissement-immich | Photos et vidéos personnelles | 2283 | Dossier d'import accessible en écriture ; bibliothèques externes facultatives en lecture seule ; base PostgreSQL sur stockage local |
| divertissement-romm | Gestion de jeux rétro, ROMs, jaquettes et sauvegardes | 8080 | Dossier ROMs en lecture seule ; dossier assets en écriture ; MariaDB persistée dans un volume Docker nommé |

Images configurées : Jellyfin 12.4, Navidrome 0.65.0, Audiobookshelf 2.39.0, Kavita 0.9.2, Immich v4.0.1 et RomM 4.9.0 avec MariaDB 11.4, avec PostgreSQL VectorChord et Valkey. Audiobookshelf 3.x n'est pas activé par défaut : il s'agit d'une version majeure récente à migrer volontairement après sauvegarde et vérification de compatibilité.

## 2. Prérequis

- Debian 12 (Bookworm) ou Debian 13 (Trixie), architecture amd64 ou arm64 pour les services du profil. Immich recommande au moins 6 Gio de RAM et 2 cœurs CPU (8 Gio et 4 cœurs conseillés).
- Le socle profiles/standards/ est obligatoire et lancé automatiquement avant le profil spécialisé si son marqueur est absent. Le script demande confirmation en mode interactif. En mode non interactif, ajouter --confirm-standards pour autoriser la mise à niveau Debian, l'installation des outils communs, l'activation des mises à jour automatiques et l'installation de Docker depuis les dépôts Debian si Docker est absent. Si Docker est déjà présent, il n'est pas réinstallé ni remplacé.
- Docker Engine installé et daemon actif sur la VM cible.
- Portainer Server, un endpoint Docker en ligne et un jeton API sont nécessaires uniquement pour l'import différé ou le mode `direct`. Le mode `prepare` ne contacte jamais Portainer.
- Pour l'import, l'endpoint doit correspondre exactement à la VM cible ; le moteur commun compare le nom de l'hôte et l'identifiant Docker Engine.
- curl, iproute2, python3, sha256sum, `ss` et Docker Compose V2. Aucun client API Portainer propre au profil n'est utilisé.
- IPv4 LAN de la VM : recommandée pour limiter la publication des ports à cette interface. Si elle est omise, le script exige une confirmation explicite avant d'exposer les ports sur toutes les interfaces.
- Stockages montés et dossiers de bibliothèques déjà présents. Un dossier indépendant est demandé pour chaque service sélectionné. Immich demande deux chemins : stockage des imports et stockage local de PostgreSQL.

Le profil réutilise Docker préparé par Standards et ne réinstalle pas un Docker déjà présent. Il ne gère jamais le cycle de vie de Portainer Server ou des Agents. Le profil Administration fournit le bootstrap local de Portainer Server et un installateur explicite de Portainer Agent pour les VM distantes. Le rattachement de chaque Agent au serveur central reste une étape manuelle. En mode `prepare`, Portainer peut être totalement absent. En mode `direct` ou lors de l'import différé, le serveur central et l'endpoint doivent déjà être opérationnels ; aucune installation de secours n'est tentée.

## 3. Dépendance au profil Portainer

Pour les modes d'import uniquement, Portainer Server doit déjà être installé sur la VM de gestion et l'endpoint de la VM cible doit être en ligne. Le dépôt ne contient pas encore le profil spécialisé qui automatise l'installation de Server et des Agents : cette étape doit être réalisée par une procédure externe jusqu'à l'ajout de ce profil d'infrastructure.

Divertissement ne crée pas d'endpoint, ne déploie aucun Agent et ne modifie pas la configuration du serveur central. Le mode `prepare` n'a besoin d'aucune donnée Portainer. Le mode `direct` demande l'URL HTTPS, l'identifiant de l'endpoint de la VM locale et un jeton API autorisé sur cet endpoint ; l'import différé demande ces informations sur la machine d'administration.

## 4. Préparer l'accès API Portainer

1. Dans Portainer, ouvrir My account > Access tokens > Add access token.
2. Créer un jeton réservé à ce script, avec les droits limités à l'environnement Docker cible et à la gestion des stacks.
3. Copier le jeton : Portainer ne l'affiche plus après fermeture de la fenêtre.
4. Relever l'identifiant numérique de l'environnement Docker (endpoint ID).
5. Saisir l'adresse HTTPS réelle du serveur Portainer lors de l'exécution ; aucun nom d'hôte ni aucune adresse n'est prédéfini dans le profil.
6. Si le serveur utilise une autorité de certification privée, exporter le certificat CA et le fournir avec --ca-cert. La vérification TLS n'est jamais désactivée.

En mode `direct`, la clé peut être conservée localement dans `/etc/vm-preparation/profiles/divertissement/portainer-api-key` avec des permissions root-only (0600). En import différé, le jeton est saisi de manière masquée sur la machine d'administration et n'est pas persisté par l'importateur. Aucun jeton n'est intégré au dépôt, aux fichiers Compose, au manifeste ou aux archives.

## 5. Choisir les stockages des services

Pendant l'installation, un ou plusieurs chemins sont demandés séparément pour chaque service sélectionné. Les bibliothèques peuvent résider sur plusieurs volumes indépendants ; chaque chemin hôte est monté dans le conteneur à un point distinct. Immich dispose d'un stockage d'import, d'une base locale et de bibliothèques externes facultatives :

| Service | Chemin demandé | Dossier visible dans le conteneur |
|---|---|---|
| Jellyfin | Un ou plusieurs dossiers contenant films et séries | Premier : `/media`, suivants : `/media/library-2`, etc. |
| Navidrome | Un ou plusieurs dossiers musicaux | Premier : `/music`, suivants : `/music/library-2`, etc. |
| Audiobookshelf | Un ou plusieurs dossiers de livres audio/podcasts | Premier : `/library`, suivants : `/library/library-2`, etc. |
| Kavita | Un ou plusieurs dossiers de mangas/BD/livres | Premier : `/library`, suivants : `/library/library-2`, etc. |
| Immich — imports | Dossier de destination des photos et vidéos importées (écriture requise) | `/data` |
| Immich — base | Dossier local pour PostgreSQL, idéalement SSD ; NFS/SMB interdits | `/var/lib/postgresql/data` |
| Immich — bibliothèque externe (facultative) | Un ou plusieurs dossiers de photos/vidéos existantes à consulter | `/external/library-1`, `/external/library-2`, etc. |

Les bibliothèques Jellyfin, Navidrome, Audiobookshelf et Kavita sont montées en lecture seule : le premier dossier conserve le chemin historique (`/media`, `/music` ou `/library`) et les suivants apparaissent sous `library-2`, `library-3`, etc. Dans Audiobookshelf et Kavita, ajouter chaque emplacement dans l'interface après import. Dans Jellyfin, ajouter les chemins de bibliothèques correspondants ; dans Navidrome, les dossiers sont regroupés sous `/music`. Immich écrit dans son dossier d'import : ce dossier ne doit pas être monté en lecture seule. RomM consulte les ROMs en lecture seule et écrit dans son dossier assets. Les secrets MariaDB et JWT RomM sont générés automatiquement et conservés dans le fichier .env local protégé en 0600. La base MariaDB utilise un volume Docker nommé indépendant des bibliothèques et doit être sauvegardée séparément. Les bibliothèques externes Immich sont montées en lecture seule sous `/external/library-N`, puis doivent être ajoutées depuis l'interface Immich. Le serveur Immich utilise PUID:PGID configuré et le script vérifie cet accès en écriture. La base PostgreSQL doit rester sur un système de fichiers local (de préférence SSD), jamais sur NFS/SMB. Le mot de passe PostgreSQL est généré automatiquement, conservé dans le fichier `.env` protégé en 0600 ; il reste dans le dossier local de déploiement et n'est pas inclus dans l'archive transférée.

La racine DATA_DIR des configurations, caches et fichiers Compose doit être choisie explicitement pendant l'installation ou avec --data-dir ; aucun chemin personnel n'est imposé par défaut. Son dossier parent doit déjà exister ; le profil ne crée que DATA_DIR et ses sous-dossiers applicatifs après confirmation. Les répertoires applicatifs manquants sont listés et leur création est soumise à confirmation. En mode non interactif, ajouter --confirm-create-data-dirs après avoir vérifié la liste attendue. Les chemins des bibliothèques doivent être absolus et déjà accessibles sur la VM. Un montage local, NFS ou autre stockage doit être monté avant le lancement du script. Les options de bibliothèques peuvent être répétées pour monter plusieurs dossiers indépendants dans un même service. Les chemins sont enregistrés et les Compose locaux sont générés avec les montages correspondants. Avant leur enregistrement définitif, chaque fichier Compose généré est validé avec Docker Compose et le fichier `.env` correspondant ; une configuration invalide bloque la suite de la préparation. Si tu ajoutes ou modifies des chemins sur une installation existante, utiliser `--force-config` pour sauvegarder puis remplacer les fichiers locaux générés ; les stacks déjà présentes dans Portainer ne sont jamais modifiées par l'importateur commun. Le profil refuse un dossier absent, mais ne peut pas distinguer à lui seul un vrai montage réseau d'un simple répertoire local existant au même chemin. Avant l'installation, vérifier les montages NFS/SMB avec `findmnt` et s'assurer que le stockage attendu est bien monté ; sinon Docker pourrait utiliser le répertoire local sous-jacent. Le profil ne crée jamais de faux dossier média. Le dossier PostgreSQL doit exister avant l’installation, être dédié à cette base et être sur un système de fichiers local. Le script refuse qu'il soit identique, imbriqué dans le dossier d'import Immich ou dans le dossier de données du profil. Il teste réellement l'accès en lecture/écriture au dossier PostgreSQL avec UID:GID 999:999, sans modifier son propriétaire. Ne pas réutiliser le dossier de médias ou celui des imports Immich. Les bibliothèques Jellyfin, Navidrome, Audiobookshelf et Kavita sont montées en lecture seule. Immich écrit dans son stockage d’import ; le serveur s'exécute avec PUID:PGID (UID:GID de l'utilisateur qui lance sudo, sinon 1000:1000), dont les droits sont vérifiés avant le déploiement.

## 6. Préparation et modes d'utilisation

Le mode par défaut est `prepare`, même si des paramètres Portainer sont déjà enregistrés. Il exécute Standards si nécessaire, vérifie les chemins et les permissions, génère les Compose et les variables, puis crée un manifeste versionné sous `DATA_DIR/deployments/`. Il ne contacte pas Portainer et ne démarre aucun conteneur applicatif.

Exemple de préparation sur la VM cible :

~~~bash
cd profiles/divertissement
sudo bash install.sh --services jellyfin,navidrome \
  --data-dir "<racine persistante choisie>" \
  --jellyfin-media-dir "<dossier films et séries>" \
  --navidrome-music-dir "<dossier musical>"
~~~

Pour sélectionner plusieurs dossiers dans une bibliothèque, répéter l'option correspondante. Immich demande son dossier d'import et son dossier PostgreSQL local ; ses bibliothèques externes sont facultatives.

Après préparation, le script affiche le dossier de déploiement et exécute automatiquement `verify-target.py` sur la VM cible. Pour exporter une archive expurgée :

~~~bash
sudo python3 profiles/common/deployment.py export \
  --directory "<dossier de déploiement affiché>" \
  --output "<archive de transfert>.zip"
~~~

Transférer l'archive vers la machine d'administration, la décompresser dans un dossier de travail, puis lancer :

~~~bash
python3 profiles/common/portainer-import.py --directory "<dossier décompressé>"
~~~

L'importateur demande l'URL HTTPS, le jeton API de manière masquée et l'endpoint. Il vérifie la preuve locale, l'identité Docker de l'endpoint, les empreintes des fichiers, les chemins de stockage et les conflits de stacks. Les secrets expurgés sont redemandés de manière masquée. L'importateur refuse toute stack déjà existante qui ne correspond pas à son historique d'import ; il ne met jamais à jour ni ne supprime une stack existante.

### Mode direct facultatif

Pour préparer et importer immédiatement depuis la VM cible, utiliser explicitement `--mode direct` ou `--direct` :

~~~bash
sudo bash install.sh --direct \
  --data-dir "<racine persistante choisie>" \
  --services jellyfin \
  --jellyfin-media-dir "<dossier multimédia>" \
  --portainer-url "<URL HTTPS Portainer>" \
  --endpoint-id "<ID de l'endpoint>" \
  --api-key-file "<fichier local protégé du jeton>"
~~~

Sans `--api-key-file`, le jeton est demandé de manière masquée. En mode non interactif, ajouter `--confirm-import` pour confirmer explicitement la création des stacks. Le mode direct utilise exactement le même moteur commun et les mêmes contrôles que l'import différé ; il n'existe pas de client API parallèle dans le profil.

### Options principales

| Option | Rôle |
|---|---|
| `--mode prepare` | Préparer localement (mode par défaut), sans Portainer |
| `--mode direct` | Préparer puis importer immédiatement dans Portainer |
| `--services LIST` | Choisir les services (Jellyfin seul par défaut) |
| `--data-dir PATH` | Racine des configurations et données persistantes, à choisir |
| `--jellyfin-media-dir PATH` | Bibliothèque Jellyfin (option répétable) |
| `--navidrome-music-dir PATH` | Bibliothèque Navidrome (option répétable) |
| `--audiobookshelf-library-dir PATH` | Bibliothèque Audiobookshelf (option répétable) |
| `--kavita-library-dir PATH` | Bibliothèque Kavita (option répétable) |
| `--immich-upload-dir PATH` | Dossier d'import Immich, en écriture |
| `--immich-db-dir PATH` | Dossier local existant pour PostgreSQL Immich |
| `--immich-external-library-dir PATH` | Bibliothèque externe Immich (facultative, répétable) |
| `--romm-roms-dir PATH` | Dossier ROMs existant, monté en lecture seule |
| `--romm-assets-dir PATH` | Dossier assets existant, accessible en écriture |
| `--bind IPv4` | IPv4 LAN de la VM ; si absente, une confirmation est requise avant publication sur toutes les interfaces |
| `--allow-all-interfaces` | Confirmer explicitement la publication sur toutes les interfaces |
| `--portainer-url URL` | URL HTTPS du serveur, uniquement pour le mode direct |
| `--endpoint-id ID` | Endpoint Docker, uniquement pour le mode direct |
| `--api-key-file FILE` | Fichier local protégé du jeton API, mode direct |
| `--ca-cert FILE` | CA privée, sans désactiver la validation TLS |
| `--confirm-standards` | Autoriser Standards en mode non interactif |
| `--confirm-create-data-dirs` | Confirmer la création des dossiers persistants manquants |
| `--confirm-import` | Confirmer l'import en mode direct non interactif |
| `--force-config` | Remplacer les fichiers locaux après sauvegarde |
| `--dry-run` | Simuler les paramètres sans modifier la VM |
| `--check` | Vérifier les conteneurs locaux déjà importés |
| `--non-interactive` | Interdire les questions interactives |

## 7. Stacks Portainer, édition et reprise

Chaque application est préparée comme une stack Compose autonome, avec un nom stable `divertissement-<service>`. Le moteur commun enregistre le Compose dans Portainer via l'API officielle : les stacks sont donc visibles dans l'interface et leur Compose ainsi que leurs variables peuvent être consultés et modifiés depuis Portainer.

L'importateur différé refuse les collisions de noms. Il ne remplace jamais une stack préexistante et ne supprime aucun volume ni aucune donnée. Si un import est interrompu après la création de certaines stacks, son fichier `import-history.json` permet de reconnaître les stacks créées par ce même import et de reprendre sans créer de doublons. Une stack existante sans correspondance exacte avec cet historique reste un conflit à résoudre manuellement.

Les changements ultérieurs peuvent être effectués dans Portainer. Pour préserver ces modifications, ne pas relancer un import qui rencontrerait les mêmes noms de stacks : l'importateur refusera volontairement le conflit. Les évolutions de Compose doivent être examinées et appliquées depuis Portainer, ou faire l'objet d'une procédure de remplacement explicitement planifiée et sauvegardée.

Les secrets restent dans les fichiers locaux protégés de la VM cible. Ils sont remplacés par des marqueurs dans l'archive de transfert et redemandés au moment de l'import. Le jeton Portainer n'est jamais inclus dans le dossier de déploiement, le manifeste ou l'archive.

## 8. Stockage, permissions et réseau

Données persistantes :

~~~text
DATA_DIR/
├── .env
├── jellyfin/config/
├── jellyfin/cache/
├── navidrome/
├── audiobookshelf/config/
├── audiobookshelf/metadata/
├── kavita/
├── immich/cache/
├── stacks/<service>/compose.yaml
└── deployments/<profil>-<VM>-<horodatage>/
    ├── manifest.json
    ├── target-verification.json
    └── <service>/{compose.yaml,stack.env,stack.env.example}
~~~

Les dossiers de configuration manquants sont créés uniquement après confirmation et appartiennent à PUID:PGID (UID:GID de l'utilisateur qui lance sudo (sinon 1000:1000)). Les dossiers existants ne sont ni déplacés, ni supprimés, ni réattribués à un autre propriétaire. Le profil ne fait aucun chown -R. Les bibliothèques sont montées en lecture seule. Le script teste les droits réels de PUID:PGID pour les bibliothèques et les données applicatives, de PUID:PGID pour le stockage d'import Immich, et de 999:999 pour la base PostgreSQL Immich.

Si BIND_ADDRESS est renseignée, les ports sont publiés uniquement sur cette interface. Si elle est vide, Docker écoute sur toutes les interfaces réseau, mais uniquement après confirmation explicite ; vérifier le pare-feu et l'isolation du LAN avant de poursuivre. Le script ne modifie pas le pare-feu. Autoriser uniquement les ports nécessaires depuis le LAN de confiance et ne pas créer de redirection Internet. L'accès distant doit passer par un VPN ou un reverse proxy HTTPS correctement sécurisé.

| Service | Adresse |
|---|---|
| Jellyfin | http://adresse-de-la-VM:8096 |
| Navidrome | http://adresse-de-la-VM:4533 |
| Audiobookshelf | http://adresse-de-la-VM:13378 |
| Kavita | http://adresse-de-la-VM:5000 |
| Immich | http://adresse-de-la-VM:2283 |
| RomM | http://adresse-de-la-VM:8080 |

## 9. Vérification

En mode direct, l'importateur attend que les conteneurs de chaque stack soient en état `running`. Après un import différé, exécuter `check.sh` sur la VM cible : ce script contrôle localement les conteneurs Docker et l'accès HTTP, sans appeler l'API Portainer. Pour Immich, il vérifie les quatre conteneurs (serveur, machine learning, Valkey et PostgreSQL). Pour RomM, il vérifie l’application et MariaDB. La sélection des services est conservée dans la configuration ; `check.sh` sans argument vérifie uniquement les services sélectionnés lors de la dernière préparation.

~~~bash
sudo bash check.sh
sudo bash check.sh --services jellyfin,navidrome --wait 120
~~~

Cette vérification ne remplace pas un test depuis un autre appareil du LAN ni un test fonctionnel de lecture des médias.

## 10. Sauvegarde et restauration

Sauvegarder régulièrement :
- les dossiers de configuration, cache et métadonnées sous $DATA_DIR ;
- le dossier de base PostgreSQL indiqué par IMMICH_DB_DIR, avec une sauvegarde cohérente de la base Immich ;
- le dossier d’import Immich indiqué par IMMICH_UPLOAD_DIR ;
- le fichier $DATA_DIR/.env ;
- le volume Docker MariaDB de RomM : effectuer un dump cohérent avant toute mise à jour ou migration (par exemple avec `docker exec divertissement-romm-db sh -c 'exec mariadb-dump -uroot -p"$MARIADB_ROOT_PASSWORD" romm' > romm-db.sql`, en protégeant le fichier de sauvegarde) ;
- le contenu des bibliothèques médias selon la politique de stockage ;
- la configuration Portainer et son volume de données sur le serveur de gestion ;
- le jeton API séparément, dans un gestionnaire de secrets (ne pas l'inclure dans les archives partagées).

Exemple de sauvegarde des données du profil :

~~~bash
sudo bash -c 'umask 077; source /etc/vm-preparation/profiles/divertissement/config.env; tar --xattrs --acls -czf "divertissement-$(date +%F).tar.gz" "$DATA_DIR"'
~~~

Le dossier `DATA_DIR/deployments/` peut contenir les fichiers `stack.env` avec des secrets réels ; conserver ces sauvegardes avec les mêmes précautions que le fichier `.env`.

Pour restaurer, arrêter les stacks depuis Portainer, restaurer les dossiers de configuration avec leurs propriétaires et permissions, puis redémarrer les stacks. Restaurer les bibliothèques médias depuis leur propre sauvegarde si nécessaire. Pour une restauration complète du serveur de gestion, restaurer également la sauvegarde Portainer selon sa documentation.

## 11. Mise à jour

Avant une mise à jour d'image :
1. lire les notes de version officielles ;
2. sauvegarder les données persistantes ;
3. modifier le tag de l'image dans le Compose du dépôt et dans les variables de stack, ou préparer la version souhaitée ;
4. examiner toute migration majeure ;
5. déployer avec le script ou depuis Portainer.

Jellyfin 12.x nécessite une base issue d'une version 10.10.7+ ou 10.11.x ; effectuer une sauvegarde complète avant migration. Audiobookshelf 3.x est volontairement laissé hors du tag par défaut pour éviter une migration majeure automatique depuis 2.x. Immich est épinglé sur v4.0.1, avec PostgreSQL 19 / VectorChord 1.5.0 et Valkey. Toute mise à jour de version doit être volontaire après lecture des notes de version et sauvegarde. Les stacks existantes ne sont pas mises à jour automatiquement par l'importateur commun : appliquer une mise à jour depuis Portainer selon les notes officielles, après sauvegarde et examen des migrations.

## 12. Dépannage

- HTTP 401/403 lors de l'import : jeton invalide ou droits insuffisants sur l'environnement et la création de stacks.
- Erreur TLS : installer la CA appropriée et relancer avec `--ca-cert`. Ne pas désactiver la validation TLS.
- Endpoint non disponible : vérifier son statut dans Portainer, l'Agent et la connectivité entre Server et VM.
- Mauvais hôte Docker : vérifier l'endpoint ID ; le moteur commun refuse un endpoint qui ne correspond pas à la VM préparée.
- Dossier média absent : vérifier le montage NFS/stockage puis fournir le chemin absolu du dossier existant.
- Port occupé : identifier le service qui utilise le port avant de changer le port ou d'arrêter un service.
- Stack déjà existante : l'importateur refuse la collision ; vérifier son historique d'import ou gérer la stack existante directement dans Portainer.
- Conteneur arrêté : consulter les logs du conteneur depuis Portainer et vérifier les permissions des dossiers.

## 13. Désinstallation et retour arrière

La suppression n'est pas automatisée afin d'éviter toute perte de données. Depuis Portainer, arrêter puis supprimer uniquement la stack concernée. Ne pas cocher la suppression des volumes. Conserver son dossier de configuration jusqu'à validation de la sauvegarde. Les dossiers médias ne sont jamais supprimés par le profil.

## 14. Limites et options futures

- L'accélération matérielle GPU Intel/AMD/NVIDIA n'est pas activée automatiquement ; elle dépend du matériel et des pilotes de la VM.
- La gestion du cycle de vie Portainer Server/Agent est hors périmètre. Aucun profil Portainer dédié n'est encore présent dans le dépôt ; cette brique doit être créée pour satisfaire entièrement la règle d'infrastructure Portainer du projet.
- Le profil cible un endpoint Docker standalone, pas Swarm ou Kubernetes.
- Aucun pare-feu, DNS, VPN, reverse proxy, TLS applicatif ou partage NFS n'est configuré par ce profil.
- Les contrôles HTTP et API ne prouvent pas que la lecture/transcodage des médias fonctionne.

## 15. Références du déploiement commun

Le contrat technique, le format du manifeste, les contrôles de cible et les procédures d'export/import sont décrits dans [profiles/common/README.md](../common/README.md) et [docs/PORTAINER_IMPORT_DIFFERE.md](../../docs/PORTAINER_IMPORT_DIFFERE.md). Les profils applicatifs doivent utiliser exclusivement ces outils communs.
