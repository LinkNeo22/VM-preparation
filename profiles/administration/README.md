# Profil Administration

## Objectif

Le profil Administration prépare une VM Debian destinée à centraliser la gestion des autres VM et de leurs services. Il étend obligatoirement le socle Standards et réutilise le moteur commun de préparation/import Portainer.

Il regroupe les fonctions d'administration déjà nécessaires au projet (Docker et intégration Portainer) et ajoute des outils de supervision et de diagnostic. Il ne réinstalle pas les applications métier du profil Divertissement.

## Services

| Service | Rôle | Statut |
|---|---|---|
| Portainer CE Server | Interface centrale de gestion des environnements Docker et des stacks | Principal, démarrage local explicite |
| Portainer Agent | Agent installé sur les VM distantes à administrer | À installer sur chaque VM distante, pas sur le serveur central |
| Uptime Kuma | Surveillance de disponibilité HTTP/TCP et alertes | Facultatif |
| Beszel Hub | Supervision légère des ressources des VM via des agents Beszel | Facultatif |
| Dozzle | Consultation des journaux Docker accessibles au moteur local | Facultatif ; interface publiée sur l'adresse de liaison LAN |

Portainer Server utilise le socket Docker local pour administrer la VM Administration. Pour les autres VM, ajouter leurs Agents comme environnements dans Portainer. Ne pas exposer le port Agent à Internet ; limiter son accès au réseau d'administration. L'Agent n'est pas lancé automatiquement depuis cette VM car il doit s'exécuter sur chaque hôte distant.

Uptime Kuma, Beszel Hub et Dozzle sont des stacks indépendantes. Les services de supervision ne sont pas nécessaires au fonctionnement de Portainer. Le script sélectionne ces quatre services par défaut ; utiliser `--services` pour réduire explicitement la sélection (par exemple `--services portainer` ou `--services uptime-kuma,dozzle`).

## Pré-requis et sécurité

- Debian 12 ou 13 et exécution avec les privilèges root.
- Socle Standards exécuté automatiquement si son marqueur est absent.
- Docker Engine et plugin Compose installés par Standards.
- Choisir une racine persistante absolue, par exemple /srv/administration (exemple uniquement, aucun chemin personnel n'est imposé).
- Fournir l'adresse IPv4 LAN réellement configurée sur cette VM avec --bind. Il est possible de ne pas la fournir, mais cela exige une confirmation explicite avec --allow-all-interfaces et publie les ports sur toutes les interfaces. Aucune adresse IP ni aucun nom de domaine n'est codé en dur.
- Les interfaces Web sont publiées uniquement sur l'adresse fournie. Le profil ne modifie pas le pare-feu ; autoriser les ports depuis le réseau d'administration uniquement.
- Le socket Docker donne des privilèges équivalents à root : Portainer et Dozzle doivent rester réservés à des administrateurs de confiance. Dozzle n'a pas d'authentification configurée dans le Compose fourni ; toute personne pouvant atteindre son port peut consulter les journaux. Ne le publier que sur un réseau d'administration de confiance et ne pas l'exposer à Internet.
- Ports publiés par les Compose actuels : Portainer CE HTTPS TCP 9443 et TCP 8000 (canal Edge Agent, non utilisé/configuré automatiquement par cette version) ; Uptime Kuma TCP 3001 ; Beszel Hub TCP 8090 ; Dozzle TCP 8888 vers le port interne 8080. Ces ports sont liés à `BIND_ADDRESS`, ou à `0.0.0.0` après confirmation explicite.
- Ne pas exposer directement les interfaces d'administration sur Internet. Utiliser un VPN ou un reverse proxy HTTPS correctement configuré.

## Préparer et démarrer

Le comportement par défaut est la préparation locale : génération et validation des Compose, sans démarrage des applications et sans contact avec Portainer.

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

Le contrôle valide les Compose locaux et affiche les conteneurs Administration présents. Il ne prétend pas vérifier la santé fonctionnelle des services distants.

## Transfert temporaire depuis les autres profils

Le profil Administration est le point d'arrivée prévu pour le transfert des archives de déploiement des profils applicatifs, sans compte SSH ni mot de passe permanent. Le récepteur réseau temporaire (jeton aléatoire à usage unique, durée de vie courte, validation stricte de l'archive, arrêt automatique) est une brique à ajouter avant d'activer ce flux. Aucun port de réception n'est ouvert par cette première version. En attendant, transférer l'archive par un canal de confiance puis utiliser l'importateur commun.

## Limites

- Le profil ne configure pas automatiquement les Agents sur les autres VM : chaque Agent doit être installé sur sa VM cible et autorisé dans Portainer. Le menu Standards propose une installation manuelle de l'Agent sur la VM courante ; cette opération n'effectue pas l'enrôlement dans le serveur central. Le profil Administration ne pousse pas d'Agent à distance.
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
