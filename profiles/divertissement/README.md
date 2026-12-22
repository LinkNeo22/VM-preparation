# Profil Divertissement

Version 2.5.0 — profil multimédia Debian 12/13. Il prépare les données et déploie dans Portainer, via son API officielle, une stack Compose indépendante pour chaque service explicitement sélectionné. Chaque application reste visible, modifiable et redéployable depuis l'interface Web Portainer.

Jellyfin est le seul service sélectionné par défaut. Navidrome, Audiobookshelf, Kavita et Immich sont optionnels et doivent être demandés explicitement avec `--services`. Le profil ne déploie jamais les cinq applications dans un unique Compose. Il ne supprime aucune stack, aucun volume et aucune donnée. Retirer un service de `--services` ne l'arrête pas et ne le supprime pas : la stack déjà déployée reste active dans Portainer jusqu'à une action manuelle explicite.

## 1. Services

| Stack Portainer | Fonction | Port LAN/TCP | Bibliothèques |
|---|---|---:|---|
| divertissement-jellyfin | Films et séries | 8096 | Un ou plusieurs dossiers multimédias choisis à l'installation |
| divertissement-navidrome | Musique et streaming audio | 4533 | Un ou plusieurs dossiers musicaux choisis à l'installation |
| divertissement-audiobookshelf | Livres audio et podcasts | 13378 | Un ou plusieurs dossiers de bibliothèques choisis à l'installation |
| divertissement-kavita | Mangas, BD et livres numériques | 5000 | Un ou plusieurs dossiers de bibliothèques choisis à l'installation |
| divertissement-immich | Photos et vidéos personnelles | 2283 | Dossier d'import accessible en écriture ; bibliothèques externes facultatives en lecture seule ; base PostgreSQL sur stockage local |

Images configurées : Jellyfin 12.4, Navidrome 0.65.0, Audiobookshelf 2.39.0, Kavita 0.9.2 et Immich v4.0.1, avec PostgreSQL VectorChord et Valkey. Audiobookshelf 3.x n'est pas activé par défaut : il s'agit d'une version majeure récente à migrer volontairement après sauvegarde et vérification de compatibilité.

## 2. Prérequis

- Debian 12 (Bookworm) ou Debian 13 (Trixie), architecture amd64 ou arm64 pour les cinq services. Immich recommande au moins 6 Gio de RAM et 2 cœurs CPU (8 Gio et 4 cœurs conseillés).
- Le socle profiles/standards/ est obligatoire et lancé automatiquement avant le profil spécialisé si son marqueur est absent. Le script demande confirmation en mode interactif. En mode non interactif, ajouter --confirm-standards pour autoriser la mise à niveau Debian, l'installation des outils communs, l'activation des mises à jour automatiques et l'installation de Docker depuis les dépôts Debian si Docker est absent. Si Docker est déjà présent, il n'est pas réinstallé ni remplacé.
- Docker Engine installé et daemon actif sur la VM cible.
- Portainer Server opérationnel et joignable en HTTPS. Il peut être sur une autre VM.
- Environnement Docker Portainer (Local, Agent ou Edge Agent Docker) correspondant à la VM sur laquelle le script est lancé. Le script compare le nom de l'hôte Docker au nom de la VM locale et refuse un mauvais endpoint.
- Un jeton API Portainer créé depuis le compte qui possède les droits nécessaires sur l'environnement et les stacks.
- curl, iproute2, python3, sha256sum, jq (installé automatiquement depuis APT s'il manque).
- IPv4 LAN de la VM : recommandée pour limiter la publication des ports à cette interface. Si elle est omise, le script exige une confirmation explicite avant d'exposer les ports sur toutes les interfaces.
- Stockages montés et dossiers de bibliothèques déjà présents. Un dossier indépendant est demandé pour chaque service sélectionné. Immich demande deux chemins : stockage des imports et stockage local de PostgreSQL.

Le profil réutilise Docker préparé par Standards et ne réinstalle pas un Docker déjà présent. Il ne fait jamais partie de la gestion de l'infrastructure Portainer : il n'installe, ne met à jour, ne supprime et ne reconfigure ni Portainer Server ni Portainer Agent. Cette responsabilité appartient au profil spécialisé « Portainer » (serveur central et rattachement des Agents). Divertissement vérifie uniquement que l'URL du serveur central et l'endpoint correspondant à cette VM sont accessibles, puis déploie ses stacks via l'API officielle. Si le serveur ou l'endpoint est absent/injoignable, le déploiement s'arrête avec un diagnostic ; il ne tente aucune installation de secours.

## 3. Dépendance au profil Portainer

Avant d'utiliser Divertissement, exécuter le profil spécialisé Portainer sur les VM concernées :
- installer/configurer Portainer Server sur la VM centrale ;
- connecter l'environnement Docker local de cette VM ;
- installer et rattacher les Portainer Agents (classique ou Edge selon le réseau) sur les autres VM ;
- vérifier que l'endpoint de cette VM apparaît en ligne dans Portainer.

Divertissement ne crée pas d'endpoint, ne déploie aucun Agent et ne modifie pas la configuration du serveur central. Il demande uniquement l'URL HTTPS du serveur, l'identifiant de l'endpoint de la VM locale et un jeton API autorisé sur cet endpoint.

## 4. Préparer l'accès API Portainer

1. Dans Portainer, ouvrir My account > Access tokens > Add access token.
2. Créer un jeton réservé à ce script, avec les droits limités à l'environnement Docker cible et à la gestion des stacks.
3. Copier le jeton : Portainer ne l'affiche plus après fermeture de la fenêtre.
4. Relever l'identifiant numérique de l'environnement Docker (endpoint ID).
5. Saisir l'adresse HTTPS réelle du serveur Portainer lors de l'exécution ; aucun nom d'hôte ni aucune adresse n'est prédéfini dans le profil.
6. Si le serveur utilise une autorité de certification privée, exporter le certificat CA et le fournir avec --ca-cert. La vérification TLS n'est jamais désactivée.

La clé est conservée dans /etc/vm-preparation/profiles/divertissement/portainer-api-key avec des permissions root-only (0600). Elle n'est jamais intégrée au dépôt, aux fichiers Compose, aux variables de stack ou aux journaux.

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

Les dossiers sont montés en lecture seule : le premier conserve le chemin historique (`/media`, `/music` ou `/library`) et les suivants apparaissent sous `library-2`, `library-3`, etc. Dans Audiobookshelf et Kavita, ajouter chaque emplacement dans l'interface après l'installation. Dans Jellyfin, ajouter les chemins de bibliothèques correspondants ; dans Navidrome, les dossiers sont regroupés sous `/music`. Immich écrit dans son dossier d'import : ce dossier ne doit pas être monté en lecture seule. Les bibliothèques externes Immich sont montées en lecture seule sous `/external/library-N`, puis doivent être ajoutées depuis l'interface Immich. Le serveur Immich utilise PUID:PGID configuré et le script vérifie cet accès en écriture. La base PostgreSQL doit rester sur un système de fichiers local (de préférence SSD), jamais sur NFS/SMB. Le mot de passe PostgreSQL est généré automatiquement, conservé dans le fichier `.env` protégé en 0600 et transmis à Portainer.

La racine DATA_DIR des configurations, caches et fichiers Compose doit être choisie explicitement pendant l'installation ou avec --data-dir ; aucun chemin personnel n'est imposé par défaut. Son dossier parent doit déjà exister ; le profil ne crée que DATA_DIR et ses sous-dossiers applicatifs après confirmation. Les répertoires applicatifs manquants sont listés et leur création est soumise à confirmation. En mode non interactif, ajouter --confirm-create-data-dirs après avoir vérifié la liste attendue. Les chemins des bibliothèques doivent être absolus et déjà accessibles sur la VM. Un montage local, NFS ou autre stockage doit être monté avant le lancement du script. Les options de bibliothèques peuvent être répétées pour monter plusieurs dossiers indépendants dans un même service. Les chemins sont enregistrés et les Compose locaux sont générés avec les montages correspondants. Avant leur enregistrement définitif, chaque fichier Compose généré est validé avec Docker Compose et le fichier `.env` correspondant ; une configuration invalide bloque la suite du déploiement. Si tu ajoutes ou modifies des chemins sur une installation existante, utiliser --force-config pour sauvegarder puis remplacer les Compose locaux générés ; les modifications distantes faites manuellement dans Portainer restent protégées par --force-update. Le profil refuse un dossier absent ou un stockage non monté : il ne crée jamais de faux dossier média sur le disque système. Le dossier PostgreSQL doit exister avant l’installation, être dédié à cette base et être sur un système de fichiers local. Le script refuse qu'il soit identique, imbriqué dans le dossier d'import Immich ou dans le dossier de données du profil. Il teste réellement l'accès en lecture/écriture au dossier PostgreSQL avec UID:GID 999:999, sans modifier son propriétaire. Ne pas réutiliser le dossier de médias ou celui des imports Immich. Les bibliothèques Jellyfin, Navidrome, Audiobookshelf et Kavita sont montées en lecture seule. Immich écrit dans son stockage d’import ; le serveur s'exécute avec PUID:PGID (UID:GID de l'utilisateur qui lance sudo, sinon 1000:1000), dont les droits sont vérifiés avant le déploiement.

## 6. Installation et déploiement automatique

Depuis la racine du dépôt :

L'installateur demande la racine des configurations et données persistantes, les chemins de stockage des services sélectionnés, puis l'adresse HTTPS de Portainer et l'identifiant de l'endpoint. Il demande ensuite l'IPv4 locale à utiliser pour publier les services. Si ce champ est laissé vide, il affiche un avertissement et demande une confirmation explicite avant de publier sur toutes les interfaces.

~~~bash
cd profiles/divertissement
sudo bash install.sh --data-dir "/chemin/que-tu-choisis" --services jellyfin,navidrome,audiobookshelf,kavita,immich
~~~

Le script demande le jeton API de manière masquée s'il n'est pas déjà présent. Il ne détecte, ne devine et ne préremplit aucune adresse réseau. Pour limiter l'écoute à une interface précise, saisir l'adresse IPv4 de cette VM à la demande ou la fournir avec `--bind`. Si le champ est vide, la publication sur toutes les interfaces n'est activée qu'après confirmation explicite ; en mode non interactif, utiliser --allow-all-interfaces pour donner cet accord.

Pour monter plusieurs dossiers distincts dans un même service, répéter l'option correspondante. Exemple avec deux bibliothèques Jellyfin :

~~~bash
sudo bash install.sh --data-dir "<racine persistante choisie>" \
  --services jellyfin \
  --jellyfin-media-dir "<dossier films>" \
  --jellyfin-media-dir "<dossier séries>" \
  --bind "<IPv4 LAN de la VM>" \
  --portainer-url "<URL HTTPS Portainer>" --endpoint-id "<ID>"
~~~

Pour Immich, ajouter éventuellement une ou plusieurs bibliothèques existantes avec `--immich-external-library-dir`. Ces dossiers sont montés en lecture seule et ajoutés ensuite depuis l'interface Immich.

Pour un jeton conservé dans un fichier sécurisé :

~~~bash
sudo bash install.sh --endpoint-id ID --api-key-file /chemin/vers/le-fichier-de-cle
~~~

Options disponibles :

| Option | Rôle |
|---|---|
| --services LIST | Choisir un ou plusieurs services (Jellyfin seul par défaut) |
| --jellyfin-media-dir PATH | Dossier médias de Jellyfin (option répétable pour plusieurs dossiers) |
| --navidrome-music-dir PATH | Dossier musical de Navidrome (option répétable) |
| --audiobookshelf-library-dir PATH | Dossier livres audio et podcasts (option répétable) |
| --kavita-library-dir PATH | Dossier mangas, BD et livres numériques (option répétable) |
| --immich-upload-dir PATH | Dossier photos/vidéos importées par Immich (écriture requise) |
| --immich-db-dir PATH | Dossier local existant pour PostgreSQL Immich (pas de NFS/SMB) |
| --immich-external-library-dir PATH | Dossier de photos/vidéos existantes à lire par Immich (facultatif, option répétable) |
| --data-dir PATH | Racine des configurations et données persistantes (obligatoire, à choisir) |
| --confirm-create-data-dirs | Confirmer la création des répertoires applicatifs manquants en mode non interactif |
| --confirm-standards | Autoriser l'exécution non interactive du socle Standards si nécessaire |
| --allow-all-interfaces | Confirmer la publication sur toutes les interfaces si --bind est omis |
| --bind IPv4 | Adresse LAN de cette VM ; sans cette option, une confirmation explicite est requise pour toutes les interfaces |
| --portainer-url URL | URL HTTPS de Portainer Server |
| --endpoint-id ID | Environnement Docker Portainer cible |
| --api-key-file FILE | Fichier contenant le jeton API |
| --ca-cert FILE | Certificat CA pour une PKI privée |
| --puid UID, --pgid GID | Identité numérique des dossiers persistants |
| --tz ZONE | Fuseau horaire |
| --force-config | Remplacer des fichiers locaux après sauvegarde |
| --force-update | Remplacer explicitement une stack Portainer divergente |
| --dry-run | Simuler sans connexion API ni modification |
| --check | Vérifier les stacks existantes |
| --non-interactive | Interdire les questions interactives |

Le script vérifie Debian, Docker, le daemon, l'adresse IP uniquement si elle est fournie, les bibliothèques, la disponibilité de Portainer et l'endpoint avant de déployer. Une stack est créée pour chaque service sélectionné via POST /api/stacks/create/standalone/string. Il ne demande pas de copier/coller le Compose dans l'interface Web.

## 7. Déploiement Portainer, édition et idempotence

Chaque application est une stack Compose autonome, avec un nom stable et un contenu Compose enregistré dans Portainer. Les stacks restent visibles dans Stacks et leur Compose et leurs variables peuvent être consultés et modifiés depuis Portainer.

À chaque réexécution :
- une stack absente est créée ;
- une stack déjà identique (Compose et variables) est laissée intacte ;
- une stack modifiée par le script depuis son dernier déploiement est mise à jour ;
- si le Compose ou les variables ont été modifiés manuellement dans Portainer, le script détecte l'écart et refuse de les écraser ;
- une stack existante sans état de suivi local (par exemple une ancienne installation) est également protégée.

Pour ajouter Immich à une installation 2.1.x à 2.4.x existante, renseigner ses deux chemins et lancer au minimum avec `--services immich --force-config` : cette option sauvegarde puis met à jour les fichiers locaux sans toucher aux quatre stacks déjà présentes. Pour une migration depuis une version 1.x ou 2.0.x, sauvegarder d'abord les données et le Compose actuel, puis renseigner les nouveaux chemins de stockage propres à chaque service. Les fichiers locaux et les stacks déjà existantes ne sont pas remplacés implicitement : lancer la migration avec --force-config et --force-update. Ces deux options sont indépendantes. Le profil sauvegarde les anciennes configurations locales et les définitions de stacks distantes avant leur remplacement forcé.

Pour forcer volontairement le remplacement d'une stack divergente, après avoir examiné les changements et effectué une sauvegarde :

~~~bash
sudo bash install.sh --force-config --force-update
~~~

Avant ce remplacement forcé, le Compose distant et les variables sont sauvegardés dans $DATA_DIR/backups/portainer/ avec des permissions restrictives. Prune reste désactivé et aucune suppression de volume n'est demandée.

L'état de suivi (identifiants de stack et empreintes SHA-256, sans secrets) est stocké dans /etc/vm-preparation/profiles/divertissement/deployments.json.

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
└── backups/portainer/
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

## 9. Vérification

Après le déploiement, l'installateur attend jusqu'à 180 secondes que les stacks existent dans Portainer, que les conteneurs soient en état running et que les interfaces répondent en HTTP 2xx/3xx depuis la VM. Pour Immich, le contrôle vérifie les quatre conteneurs (serveur, machine learning, Valkey et PostgreSQL). La sélection des services est conservée dans la configuration : `check.sh` sans argument vérifie uniquement les services sélectionnés lors de la dernière installation.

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
- le contenu des bibliothèques médias selon la politique de stockage ;
- la configuration Portainer et son volume de données sur le serveur de gestion ;
- le jeton API séparément, dans un gestionnaire de secrets (ne pas l'inclure dans les archives partagées).

Exemple de sauvegarde des données du profil :

~~~bash
sudo bash -c 'umask 077; source /etc/vm-preparation/profiles/divertissement/config.env; tar --xattrs --acls -czf "divertissement-$(date +%F).tar.gz" "$DATA_DIR"'
~~~

Pour restaurer, arrêter les stacks depuis Portainer, restaurer les dossiers de configuration avec leurs propriétaires et permissions, puis redémarrer les stacks. Restaurer les bibliothèques médias depuis leur propre sauvegarde si nécessaire. Pour une restauration complète du serveur de gestion, restaurer également la sauvegarde Portainer selon sa documentation.

## 11. Mise à jour

Avant une mise à jour d'image :
1. lire les notes de version officielles ;
2. sauvegarder les données persistantes ;
3. modifier le tag de l'image dans le Compose du dépôt et dans les variables de stack, ou préparer la version souhaitée ;
4. examiner toute migration majeure ;
5. déployer avec le script ou depuis Portainer.

Jellyfin 12.x nécessite une base issue d'une version 10.10.7+ ou 10.11.x ; effectuer une sauvegarde complète avant migration. Audiobookshelf 3.x est volontairement laissé hors du tag par défaut pour éviter une migration majeure automatique depuis 2.x. Immich est épinglé sur v4.0.1 (et non sur le tag flottant v4), avec PostgreSQL 19 / VectorChord 1.5.0 et Valkey. Toute mise à jour de version doit être volontaire après lecture des notes de version et sauvegarde. Immich v4 est une migration majeure : le profil refuse de réutiliser automatiquement un dossier PostgreSQL existant si sa version ou la version Immich précédente ne correspond pas au couple attendu. Pour migrer une base v3, effectuer d'abord une sauvegarde et suivre le [guide officiel de migration v4](https://immich.app/blog/v4-migration), notamment le passage à PostgreSQL 19 avec l'image `19-vectorchord1.5.0-upgrade` si nécessaire ; relancer ensuite le profil une fois la migration terminée.

## 12. Dépannage

- HTTP 401/403 : jeton invalide, expiré ou droits insuffisants sur l'environnement/les stacks.
- Erreur TLS : installer la CA appropriée et relancer avec --ca-cert. Ne pas désactiver la validation TLS.
- Endpoint non disponible : vérifier son statut dans Portainer, l'Agent et la connectivité entre Server et VM.
- Mauvais hôte Docker : vérifier l'endpoint ID ; le script refuse de déployer sur une autre VM.
- Dossier média absent : vérifier le montage NFS/stockage puis fournir le chemin absolu du dossier existant.
- Port occupé : identifier le service qui utilise le port avant de changer le port ou d'arrêter un service.
- Stack divergente : comparer le Compose dans Portainer ; ne pas utiliser --force-update avant d'avoir sauvegardé les modifications.
- Conteneur arrêté : consulter les logs du conteneur depuis Portainer et vérifier les permissions des dossiers.

## 13. Désinstallation et retour arrière

La suppression n'est pas automatisée afin d'éviter toute perte de données. Depuis Portainer, arrêter puis supprimer uniquement la stack concernée. Ne pas cocher la suppression des volumes. Conserver son dossier de configuration jusqu'à validation de la sauvegarde. Les dossiers médias ne sont jamais supprimés par le profil.

## 14. Limites et options futures

- L'accélération matérielle GPU Intel/AMD/NVIDIA n'est pas activée automatiquement ; elle dépend du matériel et des pilotes de la VM.
- La gestion du cycle de vie Portainer Server/Agent est volontairement hors périmètre : elle sera assurée par le profil dédié Portainer. Cette séparation est intentionnelle et ne constitue pas une fonctionnalité manquante de Divertissement.
- Le profil cible un endpoint Docker standalone, pas Swarm ou Kubernetes.
- Aucun pare-feu, DNS, VPN, reverse proxy, TLS applicatif ou partage NFS n'est configuré par ce profil.
- Les contrôles HTTP et API ne prouvent pas que la lecture/transcodage des médias fonctionne.

## 15. Préparation sans Portainer et importation différée

Le mode par défaut est `prepare` lorsqu'aucune URL et aucun endpoint Portainer ne sont configurés. Il exécute Standards, vérifie Docker/Compose, génère les Compose sélectionnés, leurs fichiers `stack.env` et un manifeste versionné sous `DATA_DIR/deployments/`, puis s'arrête sans créer de conteneur applicatif.

Exemple :

```bash
sudo bash install.sh --mode prepare \
  --services jellyfin,navidrome,audiobookshelf,kavita,immich \
  --data-dir /srv/appdata \
  --jellyfin-media-dir /srv/media/films \
  --navidrome-music-dir /srv/media/musique \
  --audiobookshelf-library-dir /srv/media/livres-audio \
  --kavita-library-dir /srv/media/livres \
  --immich-upload-dir /srv/photos/immich \
  --immich-db-dir /srv/ssd/immich-postgres
```

Après la préparation, exécuter `python3 profiles/common/verify-target.py --directory DOSSIER` depuis la racine du dépôt, sur la VM cible. Exporter ensuite le dossier avec `python3 profiles/common/deployment.py export --directory DOSSIER --output deployment.zip`. L'archive remplace les secrets par des marqueurs et ne contient aucun jeton Portainer.

Sur la machine d'administration, décompresser l'archive et lancer `python3 profiles/common/portainer-import.py --directory DOSSIER`. L'importateur demande l'URL HTTPS, le jeton API de manière masquée, puis l'endpoint. Il vérifie l'identifiant du moteur Docker, le nom de VM et la preuve de vérification locale. Les secrets expurgés sont redemandés de manière masquée.

Pour conserver le comportement de déploiement immédiat, utiliser explicitement `--mode direct` (ou `--direct`). Les stacks existantes restent protégées par le mécanisme historique du mode direct ; l'importateur différé refuse toute collision et ne met jamais à jour une stack existante.

Voir [la documentation du mécanisme commun](../common/README.md) et [le guide complet](../../docs/PORTAINER_IMPORT_DIFFERE.md).

