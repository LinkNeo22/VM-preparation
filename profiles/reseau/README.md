# Profil Réseau

Version 0.5.0 — préparation facultative de services DNS, DHCPv4 et de reverse proxy sur Debian 12/13, avec génération de stacks Compose et import différé ou direct dans Portainer.

## Périmètre de cette version

Tous les services de ce profil sont **facultatifs**. L'utilisateur peut n'en sélectionner aucun, n'en préparer qu'un, ou ajouter plusieurs services compatibles lors d'exécutions séparées. Le profil ne choisit et ne déploie jamais de service sans sélection explicite.

| Famille | Choix | Règle |
|---|---|---|
| DNS principal | AdGuard Home, Pi-hole ou Technitium DNS | Aucun ou un seul |
| DNS récursif | Unbound | Facultatif, cumulable avec un DNS principal |
| Reverse proxy | Nginx Proxy Manager ou Traefik | Aucun ou un seul |
| DHCPv4 | Kea DHCPv4 | Facultatif, indépendant des services DNS et proxy |

Le catalogue détaillé des services et leurs ports :

| Service | Usage | Ports publiés |
|---|---|---|
| AdGuard Home | DNS filtrant, interface d'administration initiale puis configurée | TCP/UDP 53, TCP 3000 et 80 |
| Pi-hole | DNS filtrant et blocage publicitaire | TCP/UDP 53, TCP 80 |
| Technitium DNS | Serveur DNS polyvalent avec interface d'administration | TCP/UDP 53, TCP 5380 et 53443 |
| Unbound | Résolveur récursif avec cache et validation DNSSEC | TCP/UDP 5335 sur l'hôte (53 dans le conteneur) |
| Nginx Proxy Manager | Reverse proxy administrable par interface Web | TCP 80, 81 (administration), 443 |
| Traefik | Reverse proxy déclaratif par fichiers dynamiques | TCP 80, 443 |
| Kea DHCPv4 | Serveur DHCPv4 avec baux persistants | UDP 67, réseau hôte (aucun port Docker publié) |

AdGuard Home, Pi-hole et Technitium DNS sont mutuellement exclusifs : ils utilisent tous le port 53. Unbound est complémentaire : il écoute sur le port hôte 5335 et peut donc coexister avec l'un des trois serveurs principaux. Le script prépare une seule stack par exécution ; relancer le profil pour ajouter un service complémentaire. Les stacks existantes ne sont ni arrêtées ni supprimées. Le secret Pi-hole est conservé dans le fichier .env même si d'autres services sont ajoutés ensuite.

**Compatibilité des ports :** AdGuard Home et Pi-hole utilisent le port 80, également requis par Nginx Proxy Manager et Traefik. Ces paires ne peuvent donc pas partager la même VM avec les ports actuels du profil. Technitium DNS peut cohabiter avec un reverse proxy. Nginx Proxy Manager et Traefik sont mutuellement exclusifs. Le script refuse les combinaisons incompatibles avant de préparer la stack.

Kea DHCPv4 est intégré comme stack indépendante. Le conteneur utilise le réseau hôte Docker : Kea écoute directement sur l'interface LAN choisie et reçoit les broadcasts DHCP, sans publication de port ni adresse IP de conteneur à inventer. L'interface, le sous-réseau, la plage, la passerelle et les DNS sont obligatoirement fournis par l'administrateur. Le générateur vérifie que l'adresse de l'interface et les paramètres sont cohérents, que la plage n'inclut ni la passerelle ni l'adresse du serveur, et que les adresses réseau/broadcast sont exclues. Le profil exige une confirmation explicite que le DHCP du routeur et tout autre DHCP concurrent sont désactivés. Avant cela, l'interface de la VM Kea doit avoir une adresse IP stable (configuration statique ou réservation durable), exclue de la plage distribuée. Le profil ne modifie pas la configuration réseau Debian. L'administrateur doit aussi exclure de la plage les adresses des équipements statiques et réservés. Cette confirmation reste une responsabilité de l'administrateur : le script ne peut pas garantir par une simple détection locale qu'aucun serveur DHCP n'existe sur le LAN.

## Standards et prérequis

- Debian 12 ou 13, architecture prise en charge par Docker.
- Le profil réutilise `profiles/standards/prepare-vm-debian.sh --profile-bootstrap` uniquement si le marqueur Standards manque. Standards n'est donc pas relancé à chaque service ajouté. En mode non interactif, ajouter `--confirm-standards` lors de la première préparation.
- Docker Engine actif et plugin Docker Compose V2, fournis par le socle.
- Les ports 53 TCP/UDP et le port d'administration choisi doivent être libres. Pour Kea, le port UDP 67 doit également être libre sur l'hôte. Le script arrête l'opération en cas de conflit ; il ne désactive pas systemd-resolved, dnsmasq, un autre DNS ou un pare-feu.
- Une IPv4 LAN attribuée à la VM est recommandée. Sans `--bind`, une confirmation explicite autorise la publication sur toutes les interfaces ; restreindre l'accès au LAN avec le pare-feu et le routeur. Pour Unbound, les ACL générées limitent en plus les requêtes au bridge Docker et, si `--bind` est fourni, au sous-réseau privé de l'interface détectée.

## Préparation

Le mode par défaut est `prepare`. Il ne démarre aucun conteneur applicatif et ne change aucun service réseau de Debian. Il génère un Compose et un dossier de déploiement pour import différé. Les stacks DNS utilisent le bridge Docker par défaut afin que le serveur principal puisse joindre Unbound sans réseau externe précréé. Les reverse proxies utilisent leurs propres stacks indépendantes ; leurs backends doivent être renseignés par l’administrateur.

Le menu interactif propose les sept services et un choix « ne rien préparer ». Aucun service n'est présélectionné. Après chaque préparation locale, le script propose d'ajouter un autre service compatible. Pour un choix CLI, `--services` accepte un service par exécution ; relancer la commande pour préparer un autre service. Kea demande en plus les paramètres DHCP et `--confirm-dhcp-authority`. En non-interactif, omettre `--services` ou utiliser `--services none` termine sans modification.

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

Pour Pi-hole ou Technitium, remplacer `adguardhome` par `pihole` ou `technitium`. Pour préparer Unbound, relancer le profil avec `--services unbound` ; il peut être ajouté après le serveur DNS principal sans remplacer sa stack. Pour le reverse proxy, utiliser `--services nginx-proxy-manager` ou `--services traefik`. Pour Kea DHCPv4, renseigner l'interface, le sous-réseau, la plage, la passerelle et les DNS, par exemple :

```bash
sudo bash profiles/install-profile.sh --profile reseau \
  --services kea --data-dir "<racine persistante>" \
  --kea-interface "<interface LAN>" \
  --kea-subnet "<sous-réseau CIDR>" \
  --kea-pool "<IPv4 début-IPv4 fin>" \
  --kea-router "<passerelle IPv4>" \
  --kea-dns "<DNS IPv4>,<autre DNS IPv4>" \
  --confirm-dhcp-authority
```

La confirmation doit être utilisée uniquement après avoir désactivé le DHCP de la box/routeur et vérifié qu'aucun autre serveur ne distribue de baux sur ce segment. Kea écoute en réseau hôte sur l'interface sélectionnée ; il n'utilise pas `--bind`. Nginx Proxy Manager et Traefik sont deux solutions alternatives ; le script refuse de préparer les deux dans le même dossier de données. Unbound écoute sur le port hôte 5335 ; pour l'utiliser comme upstream, saisir manuellement l'adresse LAN de la VM et le port 5335 dans l'interface du serveur DNS principal. Aucun upstream n'est modifié automatiquement. `--data-dir` doit être un chemin absolu dont le parent existe. La création du dossier de données demande confirmation ; en mode non interactif, ajouter `--confirm-create-data-dirs`.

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
# Ajouter --confirm-dhcp-authority si le bundle contient Kea DHCPv4.
```

Le contenu Compose est enregistré dans Portainer ; chaque service constitue une stack indépendante. L'importateur demande l'URL HTTPS, le jeton API masqué et l'endpoint. TLS reste vérifié.

### Déploiement direct

Le mode direct prépare et vérifie le même manifeste, puis appelle le moteur commun profiles/common/portainer-import.py. Pour Kea, la confirmation est transmise au moteur commun. En import différé, le moteur demande une nouvelle confirmation juste avant de créer la stack ; `--yes` ne remplace pas cette sécurité. Aucun importateur spécifique au profil n'est utilisé. Les paramètres sont --mode direct, --portainer-url, --endpoint-id et, si nécessaire, --ca-cert. Le jeton est demandé en saisie masquée. En mode non interactif, fournir --api-key-file (permissions 0600) et --confirm-import.

### Exemple de déploiement direct

Pour envoyer immédiatement une stack dans Portainer Server depuis la VM :

```bash
sudo bash profiles/install-profile.sh --profile reseau \
  --mode direct --services traefik \
  --data-dir "<racine persistante choisie>" \
  --bind "<IPv4 privée attribuée à la VM>" \
  --portainer-url "https://<serveur-portainer>" \
  --endpoint-id "<identifiant numérique de l'endpoint>"
```

Le jeton API est demandé de façon masquée. Pour une exécution automatisée, fournir également `--api-key-file`, `--confirm-import`, `--confirm-standards` si le socle est absent et `--confirm-create-data-dirs` si les dossiers doivent être créés.

## Stockage et secrets

Le profil demande une racine persistante explicite. Il liste les sous-dossiers de service à créer et demande confirmation avant leur création ; en mode non interactif, ajouter `--confirm-create-data-dirs`. Les données de chaque service sont montées depuis `DATA_DIR` vers les chemins internes définis dans les Compose. Nginx Proxy Manager utilise `nginx-proxy-manager/data` et `nginx-proxy-manager/letsencrypt`. Traefik utilise `traefik/dynamic`, monté en lecture seule ; les routes, noms d'hôtes et backends doivent être ajoutés par l'administrateur. Son tableau de bord n'est pas exposé par défaut. Nginx Proxy Manager conserve ses données et certificats dans ses deux dossiers persistants et propose son interface d'administration sur le port 81. Kea conserve ses baux dans `DATA_DIR/kea/leases/` et sa configuration générée dans `DATA_DIR/kea/conf/kea-dhcp4.conf`. La configuration est montée en lecture seule ; seul le répertoire des baux est modifiable par Kea. L'image officielle ISC `docker.cloudsmith.io/isc/docker/kea-dhcp4:3.2.1` est épinglée ; cette version publiée par ISC cible actuellement `linux/amd64` (VM x86_64 uniquement). Le conteneur utilise `network_mode: host` et les seules capacités ajoutées sont `NET_RAW` et `NET_BIND_SERVICE`, nécessaires au fonctionnement DHCP. Le fichier lie Kea à l'interface et à l'IPv4 choisies (`interface/IP`) afin d'éviter les réponses multiples sur une interface multihomée. Pour modifier le sous-réseau ou la plage, relancer `install.sh --services kea` avec les nouvelles valeurs et `--force-config` ; l'ancienne configuration est sauvegardée avant remplacement. Les sockets raw DHCPv4 contournent les règles classiques du pare-feu ; la sécurité repose donc aussi sur le choix strict de l'interface et l'isolation du segment réseau. Lors de la première connexion, terminer l'assistant d'initialisation et remplacer immédiatement les identifiants initiaux. Unbound conserve sa configuration en lecture seule dans `DATA_DIR/unbound/conf/` et son état DNSSEC dans `DATA_DIR/unbound/state/root.key`. Le dossier d'état est monté en écriture afin que le processus puisse mettre à jour l'ancre et créer ses fichiers temporaires ; le dossier et la clé sont détenus par l'UID 1000 du conteneur. Le fichier initial contient les clés KSK publiées par l'IANA au 23 décembre 2026 ; Unbound conserve ensuite leur suivi RFC 5011. L'ACL Unbound est construite à partir du sous-réseau réellement détecté sur le bridge Docker et du préfixe privé de `BIND_ADDRESS`. Si `--bind` est omis, Unbound n'accepte que les requêtes provenant du bridge Docker et de sa boucle locale ; l'accès direct depuis le LAN est alors refusé. Le mot de passe API Pi-hole est généré localement et conservé dans `.env` avec permissions 0600 ; il est expurgé de l'archive puis redemandé lors de l'import. Ne jamais partager le `.env` local en clair. Unbound n'expose pas d'interface Web ; sa configuration est administrée par son fichier Compose/configuration. L'image [11notes/unbound](https://github.com/11notes/docker-unbound) est épinglée sur la version 1.26.2 et fonctionne sans privilèges root.

Les fichiers Compose et variables ne contiennent aucune adresse IP ou aucun domaine prédéfini. Le paramètre `BIND_ADDRESS` est fourni par l'exécutant ; il peut être omis uniquement après confirmation explicite d'une publication sur toutes les interfaces.

## Configuration

Les interfaces Web d'AdGuard Home, Pi-hole et Technitium DNS servent à configurer leurs règles et zones. Unbound est préparé avec une ACL restrictive et son fichier de configuration généré. Pour Traefik, un assistant sauvegarde le fichier avant édition : sudo bash profiles/reseau/configure.sh --service traefik --file routes.yaml. L'utilisateur renseigne lui-même les noms DNS, les adresses de backend et les certificats ; aucun domaine ou backend n'est prérempli. Traefik surveille le dossier et recharge les fichiers. Vérifier ensuite ses journaux.

## Vérification

```bash
sudo bash profiles/reseau/check.sh
# Sans --services, toutes les stacks préparées sont détectées automatiquement.
# Pour ne vérifier qu'une sélection :
sudo bash profiles/reseau/check.sh --services adguardhome,unbound
# Pour le résolveur récursif :
sudo bash profiles/reseau/check.sh --services unbound
sudo bash profiles/reseau/check.sh --services nginx-proxy-manager
sudo bash profiles/reseau/check.sh --services traefik
```

Le contrôle valide chaque configuration Compose, attend les conteneurs, vérifie les réponses DNS sur UDP et TCP (requête NS de la racine DNS) et contrôle l'interface d'administration HTTP. Pour Traefik, il utilise la commande de santé CLI /ping ; pour Unbound, il vérifie le DNS et exige une réponse validée DNSSEC (bit AD) sur une requête signée, sans interface Web ; pour Kea, il vérifie la présence de l'interface, valide la configuration avec `kea-dhcp4 -t` et contrôle l'accès en écriture au stockage des baux. Sans --services, toutes les stacks préparées sont contrôlées. --services accepte une liste séparée par des virgules et --wait définit le délai maximal par service. Après déploiement, vérifier dans Portainer que le conteneur fonctionne et configurer le routeur/les clients pour utiliser ce DNS. Le profil ne remplace pas automatiquement le DNS du système hôte ou du routeur.

## Limites et prochaines étapes

- Kea est limité à DHCPv4 et à une seule interface/sous-réseau par stack. DHCPv6, réservations statiques, haute disponibilité, API de contrôle et intégration Stork ne sont pas encore configurés.

Aucune modification de routage, DHCP, pare-feu, DNS système, données existantes ou stacks Portainer n'est effectuée automatiquement.
