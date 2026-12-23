# Profil Réseau

Version 0.3.0 — préparation facultative de services DNS et de reverse proxy sur Debian 12/13, avec génération de stacks Compose importables dans Portainer.

## Périmètre de cette version

Tous les services de ce profil sont **facultatifs**. L'utilisateur peut n'en sélectionner aucun, n'en préparer qu'un, ou ajouter plusieurs services compatibles lors d'exécutions séparées. Le profil ne choisit et ne déploie jamais de service sans sélection explicite.

| Famille | Choix | Règle |
|---|---|---|
| DNS principal | AdGuard Home, Pi-hole ou Technitium DNS | Aucun ou un seul |
| DNS récursif | Unbound | Facultatif, cumulable avec un DNS principal |
| Reverse proxy | Nginx Proxy Manager ou Traefik | Aucun ou un seul |

Le catalogue détaillé des services et leurs ports :

| Service | Usage | Ports publiés |
|---|---|---|
| AdGuard Home | DNS filtrant, interface d'administration initiale puis configurée | TCP/UDP 53, TCP 3000 et 80 |
| Pi-hole | DNS filtrant et blocage publicitaire | TCP/UDP 53, TCP 80 |
| Technitium DNS | Serveur DNS polyvalent avec interface d'administration | TCP/UDP 53, TCP 5380 et 53443 |
| Unbound | Résolveur récursif avec cache et validation DNSSEC | TCP/UDP 5335 sur l'hôte (53 dans le conteneur) |
| Nginx Proxy Manager | Reverse proxy administrable par interface Web | TCP 80, 81 (administration), 443 |
| Traefik | Reverse proxy déclaratif par fichiers dynamiques | TCP 80, 443 |

AdGuard Home, Pi-hole et Technitium DNS sont mutuellement exclusifs : ils utilisent tous le port 53. Unbound est complémentaire : il écoute sur le port hôte 5335 et peut donc coexister avec l'un des trois serveurs principaux. Le script prépare une seule stack par exécution ; relancer le profil pour ajouter un service complémentaire. Les stacks existantes ne sont ni arrêtées ni supprimées.

Kea DHCP reste à intégrer séparément : ISC recommande une configuration réseau de type ipvlan pour les conteneurs DHCP, car une simple publication de port Docker ne suffit pas à recevoir correctement les broadcasts des clients sans adresse IP. La préparation de Kea demandera donc une interface, un sous-réseau, une adresse dédiée au conteneur, une plage DHCP et les options réseau. Aucun déploiement ne devra être autorisé avant vérification de l'absence d'un autre serveur DHCP.

## Standards et prérequis

- Debian 12 ou 13, architecture prise en charge par Docker.
- Le profil lance automatiquement `profiles/standards/prepare-vm-debian.sh --profile-bootstrap` si le marqueur Standards manque. En mode non interactif, ajouter `--confirm-standards`.
- Docker Engine actif et plugin Docker Compose V2, fournis par le socle.
- Les ports 53 TCP/UDP et le port d'administration choisi doivent être libres. Le script arrête l'opération en cas de conflit ; il ne désactive pas systemd-resolved, dnsmasq, un autre DNS ou un pare-feu.
- Une IPv4 LAN attribuée à la VM est recommandée. Sans `--bind`, une confirmation explicite autorise la publication sur toutes les interfaces ; restreindre l'accès au LAN avec le pare-feu et le routeur. Pour Unbound, les ACL générées limitent en plus les requêtes au bridge Docker et, si `--bind` est fourni, au sous-réseau privé de l'interface détectée.

## Préparation

Le mode par défaut est `prepare`. Il ne démarre aucun conteneur DNS et ne change pas le résolveur de Debian. Il génère un Compose et un dossier de déploiement pour import différé. Les stacks DNS utilisent le bridge Docker par défaut afin que le serveur principal puisse joindre Unbound sans réseau externe précréé. Les reverse proxies utilisent leurs propres stacks indépendantes ; leurs backends doivent être renseignés par l’administrateur.

Le menu interactif propose les six services et un choix « ne rien préparer ». Aucun service n'est présélectionné. Après chaque préparation, le script propose d'ajouter un autre service compatible. Pour un choix CLI, `--services` accepte un seul service par exécution ; relancer la commande pour préparer un autre service.

Mode interactif :

```bash
sudo bash profiles/install-profile.sh --profile reseau
```

Mode CLI :

```bash
sudo bash profiles/install-profile.sh --profile reseau \
  --services adguardhome \
  --data-dir "<racine persistante choisie>" \
  --bind "<IPv4 LAN attribuée à cette VM>" \
  --confirm-standards
```

Pour Pi-hole ou Technitium, remplacer `adguardhome` par `pihole` ou `technitium`. Pour préparer Unbound, relancer le profil avec `--services unbound` ; il peut être ajouté après le serveur DNS principal sans remplacer sa stack. Pour le reverse proxy, utiliser `--services nginx-proxy-manager` ou `--services traefik`. Les deux solutions sont alternatives et le script refuse de préparer les deux dans le même dossier de données. Unbound écoute sur le port hôte 5335 ; pour l'utiliser comme upstream, saisir manuellement l'adresse LAN de la VM et le port 5335 dans l'interface du serveur DNS principal. Aucun upstream n'est modifié automatiquement. `--data-dir` doit être un chemin absolu dont le parent existe. La création du dossier de données demande confirmation ; en mode non interactif, ajouter `--confirm-create-data-dirs`.

Les Compose sont copiés sous `DATA_DIR/stacks/SERVICE/compose.yaml`, validés avec Docker Compose, puis préparés par `profiles/common/deployment.py`. Le moteur commun produit un manifeste et l'archive d'import expurgée des secrets. Le contrôle local `verify-target.py` est exécuté sur la VM cible. Aucun appel à Portainer n'est effectué en mode prepare.

## Import Portainer

Sur la machine d'administration, après transfert du dossier généré et vérifié :

```bash
python3 profiles/common/deployment.py export \
  --directory "<dossier de déploiement>" \
  --output "<archive de transfert>.zip"
```

Décompresser l'archive puis :

```bash
python3 profiles/common/portainer-import.py --directory "<dossier décompressé>"
```

Le contenu Compose est enregistré dans Portainer ; chaque serveur DNS constitue une stack indépendante. L'importateur demande l'URL HTTPS, le jeton API masqué et l'endpoint. TLS reste vérifié.

## Stockage et secrets

Le profil demande une racine persistante explicite. Les données de chaque service sont montées depuis `DATA_DIR` vers les chemins internes définis dans les Compose. Nginx Proxy Manager utilise `nginx-proxy-manager/data` et `nginx-proxy-manager/letsencrypt`. Traefik utilise `traefik/dynamic`, monté en lecture seule ; les routes, noms d'hôtes et backends doivent être ajoutés par l'administrateur. Son tableau de bord n'est pas exposé par défaut. Nginx Proxy Manager conserve ses données et certificats dans ses deux dossiers persistants et propose son interface d'administration sur le port 81. Unbound conserve sa configuration et son fichier de confiance DNSSEC dans `DATA_DIR/unbound/conf/` ; son fichier `root.key` est détenu par l'UID 1000 utilisé par le conteneur. L'ACL Unbound est construite à partir du sous-réseau réellement détecté sur le bridge Docker et du préfixe privé de `BIND_ADDRESS`. Si `--bind` est omis, Unbound n'accepte que les requêtes provenant du bridge Docker et de sa boucle locale ; l'accès direct depuis le LAN est alors refusé. Le mot de passe API Pi-hole est généré localement et conservé dans `.env` avec permissions 0600 ; il est expurgé de l'archive puis redemandé lors de l'import. Ne jamais partager le `.env` local en clair. Unbound n'expose pas d'interface Web ; sa configuration est administrée par son fichier Compose/configuration. L'image [11notes/unbound](https://github.com/11notes/docker-unbound) est épinglée sur la version 1.26.2 et fonctionne sans privilèges root.

Les fichiers Compose et variables ne contiennent aucune adresse IP ou aucun domaine prédéfini. Le paramètre `BIND_ADDRESS` est fourni par l'exécutant ; il peut être omis uniquement après confirmation explicite d'une publication sur toutes les interfaces.

## Vérification

```bash
sudo bash profiles/reseau/check.sh --services adguardhome
# Pour le résolveur récursif :
sudo bash profiles/reseau/check.sh --services unbound
sudo bash profiles/reseau/check.sh --services nginx-proxy-manager
sudo bash profiles/reseau/check.sh --services traefik
```

Le contrôle valide la configuration Compose, attend les conteneurs, envoie une requête DNS réelle (NS de la racine DNS via UDP) et vérifie l'interface d'administration HTTP pour AdGuard Home, Pi-hole et Technitium. Pour Unbound, il teste le port UDP 5335 ; ce service n'a pas d'interface Web. Il accepte `--services` et `--wait` pour choisir le service et le délai. Après déploiement, vérifier dans Portainer que le conteneur fonctionne et configurer le routeur/les clients pour utiliser ce DNS. Le profil ne remplace pas automatiquement le DNS du système hôte ou du routeur.

## Limites et prochaines étapes

- Ajouter Kea DHCP après conception et tests de l'ipvlan, saisie/validation de l'interface, du sous-réseau, de l'adresse dédiée au conteneur, de la plage, de la passerelle, du DNS et confirmation qu'aucun autre serveur DHCP ne distribue de baux.

Aucune modification de routage, DHCP, pare-feu, DNS système, données existantes ou stacks Portainer n'est effectuée automatiquement.
