# Profil Administration

## Objectif

Le profil Administration prépare une VM Debian destinée à centraliser la gestion des autres VM et de leurs services. Il étend obligatoirement le socle Standards et réutilise le moteur commun de préparation/import Portainer.

Il regroupe les fonctions d'administration déjà nécessaires au projet (Docker et intégration Portainer) et ajoute des outils de supervision et de diagnostic. Il ne réinstalle pas les applications métier du profil Divertissement.

## Services

| Service | Rôle | Statut |
|---|---|---|
| Portainer CE Server | Interface centrale de gestion des environnements Docker et des stacks | Principal, démarrage local explicite |
| Portainer Agent | Agent installé sur les VM distantes à administrer | Installation explicite sur chaque VM distante via `agent/install.sh` |
| Uptime Kuma | Surveillance de disponibilité HTTP/TCP et alertes | Facultatif |
| Beszel Hub | Supervision légère des ressources des VM via des agents Beszel | Facultatif |
| Dozzle | Consultation des journaux Docker accessibles au moteur local | Facultatif, accès local uniquement |
| NetBox Community | Inventaire DCIM/IPAM : sites, équipements, hyperviseurs, VM, racks, interfaces, adresses et liens | Facultatif, stack autonome avec PostgreSQL et Valkey |

Portainer Server utilise le socket Docker local pour administrer la VM Administration. Pour les autres VM, installer un Agent sur chaque hôte puis l'ajouter comme environnement dans Portainer. L'Agent n'est jamais lancé sur la VM centrale par défaut. Ne pas exposer le port Agent à Internet ; limiter son accès à la VM Administration et au réseau d'administration.

Uptime Kuma, Beszel Hub et Dozzle sont des stacks indépendantes. Les services de supervision ne sont pas nécessaires au fonctionnement de Portainer.

## Pré-requis et sécurité

- Debian 12 ou 13 et exécution avec les privilèges root.
- Socle Standards exécuté automatiquement si son marqueur est absent.
- Docker Engine et plugin Compose installés par Standards.
- Choisir une racine persistante absolue, par exemple /srv/administration (exemple uniquement, aucun chemin personnel n'est imposé).
- Fournir l'adresse IPv4 LAN réellement configurée sur cette VM avec --bind. Il est possible de ne pas la fournir, mais cela exige une confirmation explicite avec --allow-all-interfaces et publie les ports sur toutes les interfaces. Aucune adresse IP ni aucun nom de domaine n'est codé en dur.
- Les interfaces Web sont publiées uniquement sur l'adresse fournie. Le profil ne modifie pas le pare-feu ; autoriser les ports depuis le réseau d'administration uniquement.
- Le socket Docker donne des privilèges équivalents à root : Portainer et Dozzle doivent rester réservés à des administrateurs de confiance.
- Portainer CE écoute en HTTPS sur 9443 ; le port 8000 sert au tunnel Edge Agent si ce mode est choisi ultérieurement.
- Ne pas exposer directement les interfaces d'administration sur Internet. Utiliser un VPN ou un reverse proxy HTTPS correctement configuré.

## Préparer et démarrer

Le comportement par défaut est `--mode prepare` : génération et validation des Compose, sans démarrage des applications et sans contact avec Portainer. Par défaut, seul Portainer est sélectionné ; Uptime Kuma, Beszel, Dozzle et NetBox doivent être demandés explicitement avec `--services`.

~~~bash
sudo bash profiles/administration/install.sh \
  --data-dir /srv/administration \
  --bind <IPv4_LAN_DE_LA_VM> \
  --services portainer,uptime-kuma,beszel-hub,dozzle
~~~

Les chemins de l'exemple sont à remplacer par les valeurs réelles. Les fichiers Compose sont copiés sous DATA_DIR/stacks/, les variables locales dans DATA_DIR/.env (permissions 0600). L'option --bind est facultative ; sans elle, confirmer explicitement --allow-all-interfaces.

### Initialiser Portainer Server

Portainer ne peut pas être importé dans sa propre instance avant son premier démarrage. Son installation locale constitue donc une exception de bootstrap, explicite et limitée à Portainer :

~~~bash
sudo bash profiles/administration/install.sh \
  --data-dir /srv/administration \
  --bind <IPv4_LAN_DE_LA_VM> \
  --services portainer,uptime-kuma,beszel-hub,dozzle \
  --bootstrap-portainer
~~~

Cette commande démarre uniquement Portainer Server via Docker Compose local. Elle ne démarre pas Uptime Kuma, Beszel ou Dozzle. Ouvrir https://<IPv4_LAN_DE_LA_VM>:9443 depuis le réseau d'administration et créer le compte administrateur initial. Le certificat initial est auto-signé ; vérifier son empreinte via un canal local de confiance avant de l'accepter. Le Compose de bootstrap reste conservé localement : Portainer ne peut pas gérer le cycle de vie de sa propre stack initiale.

Ensuite, préparer/importer les stacks facultatives via l'outil commun, en ciblant l'endpoint local de Portainer. Ne jamais importer une stack Portainer dans Portainer lui-même.

## Installer un Portainer Agent sur une VM distante

Cette opération se fait **sur chaque VM distante**, pas sur la VM Administration. Le script est une exception de bootstrap au moteur d'import : Portainer ne peut pas déployer l'Agent qui lui sert précisément à joindre l'hôte. L'installation locale est donc explicite (`--install`) et le mode par défaut ne fait que préparer les fichiers.

```bash
sudo bash profiles/administration/agent/install.sh \
  --data-dir /srv/portainer-agent \
  --bind <IPv4_LAN_DE_LA_VM_DISTANTE>
```

Sans `--bind`, il faut confirmer explicitement `--allow-all-interfaces`. Le script détecte le répertoire Docker des volumes depuis `docker info` ; `--docker-volumes-dir` permet de fournir un chemin non standard. Le Compose monte le socket Docker et le répertoire des volumes, mais ne monte pas la racine complète de l'hôte. Le port d'écoute par défaut est TCP 9001 ; `--port` permet de le modifier. Aucun pare-feu n'est modifié.

Après vérification des fichiers, démarrer l'Agent explicitement :

```bash
sudo bash profiles/administration/agent/install.sh \
  --data-dir /srv/portainer-agent \
  --bind <IPv4_LAN_DE_LA_VM_DISTANTE> \
  --install
```

Dans Portainer Server : **Environments → Add environment → Docker Standalone → Agent**. Saisir l'adresse de la VM distante et le port choisi, sans préfixe `https://` (ex. `<IPv4_LAN_DE_LA_VM_DISTANTE>:9001`). La connexion Agent utilise HTTPS avec un certificat généré par l'Agent. L'Agent standard doit être joignable depuis Portainer Server sur le port TCP choisi. Restreindre le pare-feu de l'hôte et les ACL réseau à la VM Administration ; ne jamais publier ce port sur Internet.

L'Agent standard utilise un mécanisme de première connexion (le premier Portainer qui le revendique est autorisé). Pour l'image `portainer/agent:lts` utilisée ici, `AGENT_SECRET_TIMEOUT` vaut 72 heures par défaut lorsqu'il n'est pas défini : un Agent non revendiqué peut rester en attente jusqu'à cette durée. Restreindre strictement le port à Portainer Server pendant cette période. La configuration standard du projet ne définit pas de `AGENT_SECRET` personnalisé. Si Portainer Server a été configuré avec un secret partagé, ne pas utiliser cette procédure telle quelle : l'Agent doit recevoir exactement le même secret de manière sécurisée. Cette option sera ajoutée dans une évolution dédiée plutôt que de faire passer le secret en argument de ligne de commande.

Cette variante d'Agent autonome est documentée par Portainer comme une option historique, sans les fonctions Edge ni les politiques Edge. Pour les VM derrière NAT ou sans port entrant accessible, préférer Edge Agent ; son enrôlement dépend de clés et paramètres générés par l'assistant Portainer et fera l'objet d'une intégration distincte.

Contrôler l'Agent sur la VM distante :

```bash
sudo bash profiles/administration/agent/check.sh
```

## Import des services facultatifs

Après avoir initialisé Portainer et créé son jeton API, importer le dossier de déploiement créé sous DATA_DIR/deployments/ :

~~~bash
sudo python3 profiles/common/portainer-import.py --directory "<dossier de déploiement>"
~~~

L'importateur commun demande l'URL HTTPS, le jeton API masqué et l'endpoint. Il vérifie l'identité de la cible, les empreintes, les conflits et demande une confirmation avant de créer les stacks. Les stacks restent indépendantes et administrables dans Portainer.

## Vérification

~~~bash
sudo bash profiles/administration/check.sh
~~~

Le contrôle valide les Compose locaux et affiche l’état de chaque conteneur attendu. Les stacks différées non importées sont signalées comme absentes, sans être considérées comme une erreur en mode normal. Utiliser `sudo bash profiles/administration/check.sh --require-running` pour exiger que tous les conteneurs des services sélectionnés soient démarrés. Ce contrôle ne vérifie pas la santé fonctionnelle des services distants.

## Transfert temporaire depuis les autres profils

Le profil Administration est le point d'arrivée prévu pour le transfert des archives de déploiement des profils applicatifs, sans compte SSH ni mot de passe permanent. Le récepteur réseau temporaire (jeton aléatoire à usage unique, durée de vie courte, validation stricte de l'archive, arrêt automatique) est une brique à ajouter avant d'activer ce flux. Aucun port de réception n'est ouvert par cette première version. En attendant, transférer l'archive par un canal de confiance puis utiliser l'importateur commun.

## Limites

- Les Agents standards sont préparés et démarrés explicitement sur chaque VM distante ; leur ajout comme environnement dans Portainer Server reste une étape manuelle. Edge Agent n'est pas encore intégré.
- Le récepteur de transfert temporaire n'est pas encore implémenté.
- Beszel nécessite un agent sur chaque hôte surveillé ; cette première version ne les installe pas à distance.
- Les tags d'images sont déclarés dans les Compose et doivent être revus avant les mises à jour.
- Aucun service n'est publié sur un nom de domaine ou une IP prédéfinie.

## Pilotage des VM et inventaire

Le profil Administration n'est pas dépendant de Proxmox. Il doit fonctionner avec Proxmox VE, VMware, Hyper-V, libvirt/KVM, VirtualBox, un fournisseur cloud ou sans intégration hyperviseur. Les adaptateurs d'hyperviseur sont facultatifs et séparés du cœur.

L'inventaire local permet de référencer les VM, leur rôle, l'hyperviseur et l'identifiant externe éventuels, une adresse facultative, le système, l'état déclaré, les profils installés, des tags et des notes. Il ne stocke aucun secret et ne contacte pas les VM ou hyperviseurs.

Voir [Inventaire des VM et des profils](inventory/README.md).

Exemple :

```bash
python3 profiles/administration/inventory.py --data-dir /srv/administration add \
  --id vm-media --name "VM Multimédia" --role divertissement \
  --provider proxmox --hypervisor-node "<noeud>" --vm-id "<ID_VM>" \
  --profiles divertissement

python3 profiles/administration/inventory.py --data-dir /srv/administration list
```

Le retrait d'une entrée avec `remove --confirm` ne supprime jamais la VM réelle. La découverte automatique et les actions hyperviseur seront ajoutées via des adaptateurs optionnels, avec authentification à droits minimaux et confirmation des opérations sensibles.

## Distinction des états

L'état de la VM, celui de son agent de gestion, celui de l'environnement Docker/Portainer et celui de chaque application doivent être suivis séparément. Portainer gère les conteneurs et stacks ; il ne remplace pas l'API de l'hyperviseur pour démarrer, arrêter ou modifier une VM.


### Inventaire central avec NetBox

NetBox Community est l'outil d'inventaire recommandé lorsque l'utilisateur souhaite une interface Web centralisée. Il sert de référentiel documentaire DCIM/IPAM : sites, emplacements, racks, équipements physiques, hyperviseurs, VM, interfaces, adresses IP, préfixes, VLAN et câblage logique.

NetBox ne découvre pas automatiquement les machines et ne remplace pas la supervision. Les données peuvent être saisies manuellement ; les futures intégrations Proxmox, VMware, Hyper-V, libvirt/KVM ou cloud seront des adaptateurs optionnels. Aucun hyperviseur n'est obligatoire.

La stack `netbox` comprend NetBox, son worker, PostgreSQL et deux instances Valkey (files de tâches et cache). Elle reste indépendante des autres stacks. Les volumes persistants sont créés sous `DATA_DIR/netbox/`, la configuration et les secrets sont générés localement. Les secrets ne sont pas inclus en clair dans les archives exportées ; ils doivent être renseignés dans Portainer lors de l'import.

Le port Web local est 8085, lié à l'adresse choisie avec `--bind`. La liste `NETBOX_ALLOWED_HOSTS` est initialisée avec cette adresse ; si NetBox est accédé par un nom DNS, ajouter ce nom dans cette variable du fichier `.env` avant la préparation (ou dans le `stack.env` du dossier de déploiement déjà généré). En mode `--allow-all-interfaces`, la valeur initiale est `*` : limiter alors l'accès par pare-feu ou proxy et définir une liste d'hôtes plus stricte. Ne pas exposer NetBox sur Internet. Après le premier démarrage, créer le compte administrateur :

```bash
docker exec -it administration-netbox /opt/netbox/venv/bin/python /opt/netbox/netbox/manage.py createsuperuser
```

La version de l'image NetBox est épinglée dans la configuration générée. Vérifier les notes de migration NetBox et effectuer une sauvegarde de PostgreSQL, des médias et de la configuration avant toute mise à niveau majeure. Ne pas modifier le tag d'image sans vérifier la compatibilité avec la version du projet netbox-docker.

L'inventaire JSON local (`inventory.py`) reste disponible comme mode de secours, notamment lorsque NetBox n'est pas installé. Il n'y a pas encore de synchronisation automatique entre ce fichier local et NetBox : ne pas considérer ces deux inventaires comme synchronisés.

## Catalogue communautaire d'applications Portainer

Portainer possède ses propres App Templates. Il est aussi possible d'ajouter un catalogue communautaire tiers depuis **Settings → App Templates**. Une option documentée est le projet communautaire [Lissy93/portainer-templates](https://github.com/Lissy93/portainer-templates), qui agrège des modèles d'applications et de stacks :

```text
https://raw.githubusercontent.com/Lissy93/portainer-templates/main/templates.json
```

Pour l'utiliser, ouvrir les paramètres de Portainer, renseigner l'URL dans App Templates puis enregistrer. Vérifier que le catalogue est au format v3 pris en charge par la version de Portainer utilisée.

Ce catalogue est externe et communautaire : il n'est ni maintenu ni garanti par VM-preparation. Les modèles peuvent être incomplets, obsolètes ou demander des privilèges importants. Lire et vérifier chaque Compose, les images, les volumes, les ports, les variables et les permissions avant de déployer. Les modèles du catalogue ne suivent pas automatiquement les règles VM-preparation sur les chemins de stockage, les secrets et la préparation différée.

Aucun catalogue officiel VM-preparation n'est créé, intégré ou configuré automatiquement. L'utilisateur choisit librement s'il souhaite ajouter un catalogue tiers dans Portainer.


### Modifier les hôtes autorisés NetBox après préparation

Le fichier `DATA_DIR/.env` sert à générer le dossier de déploiement. Après une préparation, l'importateur utilise la copie `stack.env` située dans le dossier `DATA_DIR/deployments/administration-*/netbox/`. Si le nom DNS ou les hôtes autorisés changent après la préparation, modifier `NETBOX_ALLOWED_HOSTS` dans ce `stack.env` avant l'import. Ne pas modifier uniquement le `DATA_DIR/.env` en pensant que l'archive déjà générée sera actualisée. Pour une nouvelle préparation, modifier plutôt `DATA_DIR/.env` puis relancer le profil.

### Déploiement direct

Après avoir initialisé Portainer Server et créé son compte administrateur, il est possible d'utiliser `--mode direct` pour lancer l'importateur commun à la fin de la préparation. L'importateur demande l'URL HTTPS, le jeton API masqué et l'endpoint, puis conserve ses contrôles de cible et de conflit. Ce mode est interactif ; pour une exécution automatisée avec `--non-interactive`, utiliser `prepare` puis lancer l'importateur dans une session dédiée. Ne pas combiner `--mode direct` avec `--bootstrap-portainer` : le premier démarrage de Portainer nécessite une initialisation manuelle avant l'import. Le mode par défaut reste `prepare`.


## Sauvegarde, restauration et retour arrière

Les données persistantes sont conservées sous `DATA_DIR`. Le fichier `.env` contient des secrets indispensables à la reconnexion aux bases : le sauvegarder séparément, avec des permissions strictes, et ne jamais le joindre à une archive de transfert.

Pour NetBox, effectuer une sauvegarde cohérente en arrêtant temporairement le worker et le serveur Web, puis exporter PostgreSQL et les fichiers associés :

```bash
restart_netbox() { docker start administration-netbox administration-netbox-worker >/dev/null 2>&1 || true; }
trap restart_netbox EXIT
docker stop administration-netbox-worker administration-netbox
install -d -m 0700 /chemin/de/sauvegarde/netbox
docker exec administration-netbox-postgres pg_dump -U netbox -d netbox \
  > /chemin/de/sauvegarde/netbox/netbox.sql
tar -C /chemin/reel/DATA_DIR/netbox -czf \
  /chemin/de/sauvegarde/netbox/netbox-files.tar.gz \
  configuration media reports scripts
cp -a /chemin/reel/DATA_DIR/.env /chemin/de/sauvegarde/netbox/env
chmod 0600 /chemin/de/sauvegarde/netbox/env
docker start administration-netbox administration-netbox-worker
trap - EXIT
```

Conserver également les données PostgreSQL et Valkey si l'objectif est une restauration complète à l'identique ; pour une sauvegarde portable, le dump SQL, les médias, les scripts, les rapports et la configuration constituent les éléments applicatifs à restaurer. Tester périodiquement la restauration sur une instance isolée avant de considérer la sauvegarde comme valide.

Pour restaurer, arrêter les stacks NetBox dans Portainer, restaurer les répertoires et le fichier `.env` sauvegardés, démarrer PostgreSQL et Valkey, réimporter le dump SQL dans la base NetBox vide, puis démarrer NetBox et son worker. Ne jamais restaurer un dump sur une base contenant des données à conserver. Vérifier la compatibilité des versions NetBox/PostgreSQL avant toute restauration croisée.

Pour un retour arrière, supprimer les stacks facultatives depuis Portainer après sauvegarde. Ne pas utiliser `docker compose down -v` et ne pas supprimer `DATA_DIR` automatiquement : les volumes bind-mountés contiennent les données. Le bootstrap Portainer peut être arrêté avec son Compose local, mais son dossier de données doit être conservé tant que l'instance doit pouvoir être restaurée. Aucune commande de désinstallation destructive n'est fournie.

## Dépannage

- **NetBox ne démarre pas** : vérifier les logs des cinq conteneurs, l'état de PostgreSQL/Valkey, les secrets conservés dans `.env` et l'état de santé des dépendances.
- **Échec d'écriture des médias/rapports/scripts** : vérifier que les répertoires correspondants sont `root:root` avec écriture groupe (`0770`) ; relancer `verify-target.py` après correction.
- **Erreur d'hôte autorisé** : vérifier `NETBOX_ALLOWED_HOSTS` dans le `stack.env` du dossier de déploiement réellement importé.
- **Port 8085 déjà utilisé** : identifier le processus ou conteneur qui publie ce port. Seul le conteneur Web NetBox peut être considéré comme propriétaire du port.
- **Base inaccessible après reconfiguration** : restaurer le `.env` sauvegardé. Ne jamais générer un nouveau mot de passe DB pour une base PostgreSQL déjà initialisée.
- **Une stack n'apparaît pas dans Portainer** : vérifier que le dossier de déploiement est complet, que la preuve de cible est présente et que l'endpoint sélectionné correspond à l'identité Docker du manifeste.


## Inventaire et connecteurs hyperviseurs

L'inventaire local peut être alimenté manuellement ou par des connecteurs facultatifs :

- Proxmox VE : API en lecture seule pour les VM QEMU et conteneurs LXC.
- VMware vCenter : API REST vSphere en lecture seule. Les hôtes ESXi autonomes ne sont pas encore pris en charge.
- Microsoft Hyper-V : export local via PowerShell sur l'hôte Windows, puis import du fichier JSON sur la VM Administration.

Aucun connecteur n'est activé automatiquement et aucun hyperviseur n'est requis. Les connexions API utilisent HTTPS avec validation TLS et des identifiants saisis de manière masquée. Les connecteurs ne démarrent, n'arrêtent, ne créent, ne suppriment ou ne modifient aucune VM.

Consulter [la documentation de l'inventaire et des connecteurs](inventory/README.md) et [les procédures Proxmox, VMware et Hyper-V](inventory/HYPERVISEURS.md).

La synchronisation commence par une simulation. L'option --apply est nécessaire pour écrire dans l'inventaire. Les adresses, rôles, profils, tags et notes saisis manuellement sont préservés ; aucune entrée absente de la source n'est supprimée.
