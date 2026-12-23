# Documentation – Préparation des VM Debian

**Projet :** Homelab  
**Script :** `prepare-vm-debian.sh`  
**Version du script :** 2.1.0  
**Version de la documentation :** 2.1.0  
**Compatibilité annoncée par le script :** Debian 12 (Bookworm) et Debian 13 (Trixie)

## 1. Objectif

Le script `prepare-vm-debian.sh` automatise la préparation initiale des machines virtuelles Debian du homelab avant le déploiement des services et conteneurs.

Il est prévu pour être exécuté indépendamment sur chaque VM depuis sa console Proxmox.

## 2. Fonctionnalités

| Fonctionnalité | Description |
|---|---|
| Mise à jour | Actualisation APT, `full-upgrade`, suppression des paquets inutiles et nettoyage |
| Outils essentiels | Outils système, réseau et client NFS |
| Utilisateur | Installation de `sudo` si nécessaire et ajout du compte appelant au groupe `sudo` |
| Docker | Choix entre les paquets Debian (`docker.io`) et le dépôt APT officiel Docker (`docker-ce`) |
| Docker Compose | Détection de Compose ; Compose V2 et Buildx sont installés avec le dépôt officiel Docker |
| Diagnostic | Contrôle non destructif avec `--check` ou depuis le menu interactif |
| Exécution sûre | Verrouillage contre les doubles lancements et journal à permissions restreintes |
| Portainer Agent | Installation facultative après Docker |
| NFS | Ajout de plusieurs partages NFS par VM |
| Montage persistant | Enregistrement dans `/etc/fstab` |
| QEMU Guest Agent | Installation facultative pour les VM Proxmox |
| Nom d'hôte | Modification facultative du nom de la VM |
| Journalisation | Enregistrement des opérations dans un fichier de log |

## Profils spécialisés

Le dépôt propose des profils spécialisés dans le dossier profiles/. Le socle commun est préparé par profiles/standards/ ; le sélecteur central est profiles/install-profile.sh.

Lister les profils et lancer les profils Administration, Divertissement ou Réseau :

~~~bash
bash profiles/install-profile.sh --list-profiles
sudo bash profiles/install-profile.sh --profile administration
sudo bash profiles/install-profile.sh --profile divertissement
sudo bash profiles/install-profile.sh --profile reseau
~~~

Le profil Administration prépare Portainer CE Server (bootstrap local explicite avec `--bootstrap-portainer`) et des stacks facultatives Uptime Kuma, Beszel Hub et Dozzle ; il n'installe pas les Agents sur les VM distantes. Le profil Divertissement prépare les bibliothèques et génère une stack indépendante par application (Jellyfin, Navidrome, Audiobookshelf, Kavita, Immich et RomM). Son mode `prepare` est toujours le mode par défaut et ne nécessite pas Portainer Server ; l'import dans Portainer se fait ensuite depuis une machine d'administration ou en mode `direct` explicitement demandé. Si le socle standards n'a pas encore été terminé, l'installateur le lance avant de poursuivre. Consulter profiles/README.md et profiles/divertissement/README.md pour le profil multimédia. Le profil Réseau v0.5.0 propose des services facultatifs : AdGuard Home, Pi-hole ou Technitium DNS (un DNS principal), Unbound (résolveur récursif), Kea DHCPv4, Nginx Proxy Manager ou Traefik (un reverse proxy). Le menu permet de n'en sélectionner aucun ou d'en ajouter plusieurs compatibles. Il prend en charge la préparation locale, l'import différé et le mode direct via le moteur commun Portainer. Kea DHCPv4 est intégré dans une stack indépendante en réseau hôte Docker. L'interface, le sous-réseau, la plage, la passerelle et les DNS doivent être fournis ; l'adresse de la VM doit être stable et hors de la plage, et l'installation exige une confirmation explicite que tout DHCP concurrent a été désactivé. Aucune configuration DHCP, DNS système ou pare-feu n'est modifiée automatiquement. Voir profiles/reseau/README.md pour les prérequis, ports et procédures.

## 3. Prérequis et comportement

- Le script prend en charge Debian 12 et Debian 13.
- Une connexion réseau et des dépôts APT Debian fonctionnels sont nécessaires pour installer les paquets.
- Le script peut être lancé depuis un compte standard : il tente d'obtenir les privilèges root avec `sudo`, puis avec `su` si nécessaire.
- Le compte utilisateur détecté est ajouté au groupe `sudo`. Une déconnexion/reconnexion est nécessaire pour que l'appartenance au groupe soit prise en compte.
- Si le script est lancé directement depuis une session root sans utilisateur appelant détecté, il demande le nom du compte non-root à ajouter au groupe `sudo`.
- Aucun redémarrage automatique n'est effectué.

Le script ne configure pas le pare-feu, ne modifie pas SSH et ne change pas les paramètres réseau (adresses IP, DNS ou interfaces).

## 4. Outils essentiels installés

La sélection comprend notamment :

- Système : `curl`, `wget`, `git`, `nano`, `htop`, `btop`, `unzip`, `zip`, `rsync`, `sudo`.
- Réseau : `iproute2`, `iputils-ping`, `dnsutils`, `net-tools`, `traceroute`.
- NFS : `nfs-common`.

Les paquets absents des dépôts configurés sont signalés et ignorés.

## 5. Docker et Portainer Agent

Le menu propose deux sources d'installation de Docker :

1. **Dépôts Debian** : installe `docker.io`, puis `docker-compose` et `docker-buildx` lorsqu'ils sont disponibles. Les versions sont celles maintenues par Debian.
2. **Dépôt officiel Docker** : configure la clé APT et la source officielle, puis installe `docker-ce`, `docker-ce-cli`, `containerd.io`, `docker-compose-plugin` et `docker-buildx-plugin`. Cette option fournit le plugin Compose V2.

Lors du passage au dépôt officiel Docker, le script détecte les paquets Debian/tiers incompatibles, vérifie les paquets requis et simule la transaction avec `apt-get -s remove`. Il affiche les suppressions prévues et demande confirmation avant toute suppression réelle. **Il ne supprime pas `/var/lib/docker`** : les conteneurs, images et volumes ne sont pas effacés par cette étape, mais le service Docker peut être interrompu pendant le changement de moteur. Ne mélange pas les deux sources de paquets sur une même installation.

Le script vérifie ensuite que la commande `docker` existe et que le service `docker` est actif. Il teste `docker compose` et, en repli, `docker-compose`.

Après l'installation de Docker, il propose d'installer Portainer Agent sur la VM courante. Cette installation ne crée pas automatiquement l'environnement dans Portainer Server : le rattachement et la vérification de l'endpoint restent à effectuer dans Portainer.

Paramètres de l'Agent :
- Nom du conteneur : `portainer_agent`
- Port publié : TCP `9001`
- Politique de redémarrage : `always`
- Image : `portainer/agent:<version saisie>`
- Adresse d'écoute : IP IPv4 de la route par défaut si détectée ; si aucune IP n'est trouvée, une saisie est obligatoire. `0.0.0.0` exige une confirmation explicite
- Secret : prise en charge facultative de `AGENT_SECRET`, saisi sans affichage

Il faut saisir une version correspondant au serveur Portainer. Si un conteneur `portainer_agent` existe déjà, le script télécharge d'abord l'image demandée, puis demande confirmation avant de remplacer le conteneur.

**Sécurité :** l'Agent dispose d'un accès privilégié au moteur Docker et à des ressources de l'hôte. Le port 9001 ne doit jamais être exposé directement sur Internet. Par défaut, le script propose l'IP de l'interface utilisée par la route par défaut ; tu peux saisir l'IP Tailscale si le serveur Portainer doit joindre l'Agent par le VPN. L'écoute sur toutes les interfaces (`0.0.0.0`) exige une confirmation explicite. Autorise uniquement le serveur Portainer à s'y connecter. Si le serveur ne peut pas ouvrir de connexion entrante vers la VM, étudie Portainer Edge Agent. Si `AGENT_SECRET` est activé sur Portainer Server, la même valeur doit être renseignée pour l'Agent.

## 6. Configuration des partages NFS

Le menu NFS permet d'ajouter plusieurs partages sur une même VM. Pour chaque partage, le script demande :

1. L'adresse IP ou le nom DNS du serveur NFS.
2. Le chemin exporté sur le serveur.
3. Le point de montage local sur la VM.
4. Le mode de montage.
5. Si le partage sera utilisé par Docker.

Exemple fictif :

| Paramètre | Exemple |
|---|---|
| Serveur NFS | `192.168.1.100` |
| Chemin exporté sur le serveur | `/DATAS/Media` |
| Point de montage sur la VM | `/mnt/Media` |
| Mode | Automontage |
| Utilisé par Docker | Oui |

Deux modes sont proposés :

- **Automontage au premier accès** : systemd déclenche le montage lorsqu'un processus accède au point de montage. Cela évite de devoir monter immédiatement le partage au démarrage.
- **Montage au démarrage** : le système tente de monter le partage au démarrage.

Les entrées sont préparées dans des fichiers temporaires, puis vérifiées avec `findmnt --verify --tab-file` avant remplacement. Une sauvegarde horodatée de `/etc/fstab` est conservée. Le fichier d'état NFS et `/etc/fstab` sont mis à jour ensemble ; si le rechargement systemd ou l'activation d'un nouvel automontage échoue, l'ancienne configuration est restaurée.

Les paramètres gérés par le script sont conservés dans `/etc/prepare-vm-debian/`. Le fichier `/etc/prepare-vm-debian/nfs-mounts.tsv` conserve l'état des partages ajoutés par le script.

### Partages utilisés par Docker

Si un partage est déclaré comme utilisé par Docker, le script crée une dépendance systemd pour que le service Docker prenne en compte le point de montage avant son démarrage.

Cela réduit le risque que les conteneurs écrivent dans le répertoire local sous-jacent lorsque le partage réseau n'est pas monté. Il reste important de vérifier que le serveur NFS est joignable et que le montage fonctionne avant de déployer les conteneurs.

Lorsqu'un partage déjà géré par le script est saisi de nouveau, les paramètres demandés (source, mode de montage et utilisation par Docker) sont comparés à l'état enregistré. En cas de différence, le script vérifie la source réellement montée, arrête proprement les unités systemd et refuse de démonter un autre système de fichiers. Il ne commence le remplacement qu'après validation de la nouvelle table, et tente de restaurer l'ancien montage en cas d'échec. Une entrée fstab préexistante que le script ne gère pas reste protégée et doit être modifiée manuellement.

Pour les partages déclarés comme utilisés par Docker, le drop-in systemd ajoute une dépendance sur les points de montage NFS ainsi qu'un ordre après `network-online.target`. Le service Docker ne doit donc pas démarrer avant les montages requis.

Le script ne configure pas le serveur NFS lui-même : l'export doit déjà exister et autoriser l'adresse de la VM.

## 7. QEMU Guest Agent et nom d'hôte

### QEMU Guest Agent

L'option installe le paquet `qemu-guest-agent` et tente d'activer puis de démarrer son service. Si le service ne devient pas actif, vérifier que le périphérique correspondant est activé dans les paramètres de la VM Proxmox.

### Nom d'hôte

Le menu permet de modifier le nom de la machine, par exemple `VM-Divertissement` ou `VM-Productivite`. Le script met également à jour le nom associé à `127.0.1.1` dans `/etc/hosts` (avec sauvegarde du fichier) afin d'éviter de conserver une ancienne résolution locale.

## 8. Installation sur une VM Debian vierge

### 8.1. Installation rapide en une commande

La méthode recommandée évite de copier le contenu du script dans Nano et ne nécessite pas d'installer Git. Depuis la console Proxmox de la VM, colle le bloc suivant :

```bash
set -e

if [ "$(id -u)" -eq 0 ]; then
  apt-get update
  apt-get install -y ca-certificates curl
elif command -v sudo >/dev/null 2>&1 && sudo -v; then
  sudo apt-get update
  sudo apt-get install -y ca-certificates curl
else
  su -c 'apt-get update && apt-get install -y ca-certificates curl'
fi

INSTALLER="$(mktemp /tmp/prepare-vm-install.XXXXXX)"
trap 'rm -f "$INSTALLER"' EXIT
curl -fsSL --retry 3 \
  https://raw.githubusercontent.com/LinkNeo22/VM-preparation/main/install.sh \
  -o "$INSTALLER"
bash "$INSTALLER"
```

Le bloc installe uniquement les outils nécessaires au téléchargement (`ca-certificates` et `curl`), en utilisant root, sudo ou su selon les possibilités de la VM. L'installateur est d'abord enregistré dans un vrai fichier temporaire : le menu conserve ainsi l'accès au clavier. Il récupère ensuite la dernière version stable publiée sur GitHub, télécharge son empreinte SHA-256, la vérifie, puis exécute le préparateur depuis un vrai fichier temporaire.

La VM doit disposer d'un accès réseau et de dépôts APT Debian fonctionnels. La commande peut être lancée depuis un compte root ou un compte standard disposant de sudo ou du mot de passe root.

### 8.2. Choisir une version précise

Par défaut, l'installateur utilise la dernière release stable. Pour verrouiller une version, télécharge d'abord l'installateur puis définis `PREPARE_VM_VERSION` :

```bash
curl -fsSL https://raw.githubusercontent.com/LinkNeo22/VM-preparation/main/install.sh -o install.sh
PREPARE_VM_VERSION=2.1.0 bash install.sh
```

Pour exécuter cette version directement depuis la console, le téléchargement manuel est également possible :

```bash
curl -fL https://github.com/LinkNeo22/VM-preparation/releases/download/v2.1.0/prepare-vm-debian.sh -o prepare-vm-debian.sh
curl -fL https://github.com/LinkNeo22/VM-preparation/releases/download/v2.1.0/prepare-vm-debian.sh.sha256 -o prepare-vm-debian.sh.sha256
sha256sum --check prepare-vm-debian.sh.sha256
bash prepare-vm-debian.sh
```

La sélection d'une version précise télécharge les fichiers de la release correspondante. La première release (v2.1.0) peut être publiée depuis GitHub : ouvrir **Actions → Publish stable release → Run workflow**, sélectionner la branche `main`, puis conserver `2.1.0` dans le champ `version`. Le workflow vérifie que cette valeur correspond à `SCRIPT_VERSION`, crée le tag et publie les deux fichiers nécessaires à l'installateur.

### 8.3. Téléchargement et lancement manuels

Pour conserver le fichier et l'examiner avant exécution :

```bash
curl -fL https://github.com/LinkNeo22/VM-preparation/releases/latest/download/prepare-vm-debian.sh -o prepare-vm-debian.sh
curl -fL https://github.com/LinkNeo22/VM-preparation/releases/latest/download/prepare-vm-debian.sh.sha256 -o prepare-vm-debian.sh.sha256
sha256sum --check prepare-vm-debian.sh.sha256
bash prepare-vm-debian.sh
```

Le script peut aussi être lancé depuis un clone Git du dépôt. Dans ce cas, utiliser `bash prepare-vm-debian.sh` depuis le répertoire du projet. `chmod +x` n'est pas nécessaire lorsqu'il est lancé explicitement avec Bash.

## 9. Menu principal

Le menu du script propose les opérations suivantes :

| Choix | Action |
|---:|---|
| 1 | Mise à jour complète du système |
| 2 | Installer les outils essentiels |
| 3 | Installer Docker et choisir sa source APT |
| 4 | Installer Portainer Agent |
| 5 | Configurer les montages NFS |
| 6 | Activer les mises à jour automatiques |
| 7 | Installer QEMU Guest Agent |
| 8 | Modifier le nom d'hôte |
| 9 | Afficher les informations système et les montages |
| 10 | Lancer la préparation complète |
| 11 | Diagnostic système sans modification |
| 0 | Quitter |

La préparation complète demande confirmation, puis enchaîne les mises à jour, les outils essentiels, les mises à jour automatiques et propose Docker, NFS, QEMU Guest Agent et le changement de nom d'hôte.

## 10. Mises à jour automatiques et journaux

L'option dédiée installe `unattended-upgrades` et active les tâches périodiques APT pour les mises à jour des dépôts Debian officiels correspondant à la version installée : base, dépôt `-updates` et sécurité. Les motifs de dépôts sont définis explicitement dans la configuration du script ; les dépôts tiers et backports ne sont pas ajoutés à cette sélection.

Les redémarrages automatiques sont désactivés. Les paramètres de périodicité du script sont écrits dans `/etc/apt/apt.conf.d/99prepare-vm-periodic` ; le fichier Debian global `/etc/apt/apt.conf.d/20auto-upgrades` n'est pas remplacé. Les paramètres propres à `unattended-upgrades` restent dans `/etc/apt/apt.conf.d/52prepare-vm-unattended-upgrades`.

Fichiers et journaux utiles :

- Journal du script : `/var/log/prepare-vm-debian.log` (les erreurs de commande indiquent aussi le code de retour et la ligne concernée)
- Journaux unattended-upgrades : `/var/log/unattended-upgrades/`
- Configuration du script : `/etc/prepare-vm-debian/`
- Périodicité APT : `/etc/apt/apt.conf.d/99prepare-vm-periodic`
- Configuration unattended-upgrades : `/etc/apt/apt.conf.d/52prepare-vm-unattended-upgrades`
- Montages persistants : `/etc/fstab` (sauvegardes horodatées `/etc/fstab.prepare-vm.*.bak`)

## 11. Vérifications après préparation

Avant de déployer les services, vérifier notamment :

```bash
sudo -v
docker --version
docker-compose --version
systemctl status docker
findmnt
```

Selon la version Debian, Compose peut être exposé sous la forme de la commande `docker-compose` ou du plugin `docker compose`. Le script teste les deux formes et affiche un avertissement si aucune n'est installée.

Pour contrôler les montages NFS :

```bash
cat /etc/fstab
findmnt -t nfs,nfs4
```

Pour vérifier l'Agent :

```bash
docker ps --filter name=portainer_agent
```

## 12. Limites et précautions

- Le script ne configure pas les exports NFS côté serveur.
- Les chemins NFS acceptés doivent être absolus et ne pas contenir d'espaces.
- La disponibilité des paquets `docker-compose` et `docker-buildx` dépend des dépôts de la version Debian ; le moteur `docker.io`, lui, est obligatoire pour l'option Docker.
- Portainer Agent publie le port TCP 9001 sur l'adresse sélectionnée. L'adresse de la route par défaut est proposée ; `0.0.0.0` demande une confirmation explicite. Ce port ne doit pas être exposé à Internet et doit être limité au réseau d'administration ou au VPN.
- Si le service QEMU Guest Agent ne démarre pas, vérifier que le périphérique correspondant est activé dans la configuration de la VM Proxmox.
- Le paquet Debian `docker-compose` n'est pas nécessairement la même version ni le même mode de distribution que le plugin Compose proposé par le dépôt Docker.
- L'ajout au groupe `sudo` ne prend effet dans les sessions existantes qu'après reconnexion.
- Les mises à jour automatiques peuvent modifier les versions des logiciels installés depuis les dépôts Debian.
- Avant une utilisation en production, vérifier les paramètres NFS, la connectivité au serveur, la version de Portainer et le contenu du journal.

---

**Document de référence :** documentation du script `prepare-vm-debian.sh` fourni dans cette conversation.  


## 13. Validation du script

Le dépôt exécute automatiquement une vérification à chaque modification de `prepare-vm-debian.sh` :

- `bash -n prepare-vm-debian.sh` pour contrôler la syntaxe Bash.
- `shellcheck --severity=error prepare-vm-debian.sh` pour détecter les erreurs statiques de niveau bloquant.

Cette validation ne remplace pas un essai d'installation sur une VM Debian 12 ou Debian 13 réelle.

## 14. Options en ligne de commande

Le script accepte les options suivantes, sans ouvrir le menu :

| Commande | Fonction |
|---|---|
| `./prepare-vm-debian.sh --help` | Affiche l'aide |
| `./prepare-vm-debian.sh --version` | Affiche la version du script |
| `./prepare-vm-debian.sh --check` | Effectue un diagnostic sans élévation root, sans écrire de journal et sans modifier la VM |

Le diagnostic affiche notamment l'espace disque disponible, la mémoire, l'état de systemd, la présence des commandes nécessaires, la résolution DNS de `deb.debian.org` et la présence d'index APT. Un avertissement n'interrompt pas le diagnostic ; il indique un point à vérifier avant la préparation.

## 15. Sécurité et comportement

- Le script utilise un verrou `flock` pour empêcher deux préparations simultanées lorsqu'il est disponible.
- Le journal est créé avec des permissions limitées à root.
- Le menu NFS avertit avant de monter un partage sur un répertoire local non vide, car le contenu local serait masqué pendant le montage.
- Le choix d'une adresse précise pour Portainer Agent est vérifié contre les adresses IPv4 configurées sur la VM.
- Le secret Portainer est demandé sans être affiché et n'est pas écrit dans le journal.
- La commande `--check` est conçue pour être non destructive. Elle ne modifie ni APT, ni systemd, ni la configuration locale.

Le workflow GitHub Actions contrôle la syntaxe Bash, ShellCheck, les options d'aide/version, le caractère non destructif de `--check` et le démarrage du menu sous Debian 12 et Debian 13.

## 16. Publication des versions stables

Le numéro de version est défini dans `SCRIPT_VERSION` dans `prepare-vm-debian.sh`. Pour publier une nouvelle version stable :

1. Mettre à jour `SCRIPT_VERSION` et les versions indiquées dans le README.
2. Fusionner les modifications dans `main` après validation de la CI.
3. Créer et pousser un tag Git correspondant exactement au numéro du script.

Exemple pour la version 2.1.0 :

```bash
git checkout main
git pull --ff-only origin main
git tag -a v2.1.0 -m "Release v2.1.0"
git push origin v2.1.0
```

Le workflow GitHub Actions déclenché par le tag vérifie la syntaxe Bash, ShellCheck et la concordance entre le tag et `SCRIPT_VERSION`. Il calcule ensuite l'empreinte SHA-256 et publie une GitHub Release contenant le script et son fichier `.sha256`.

L'installateur `install.sh` télécharge uniquement les artefacts d'une release publiée. Les VM déjà préparées ne sont pas mises à jour automatiquement.


## Préparation des stacks et importation différée dans Portainer

Le profil Divertissement peut désormais préparer une VM sans Portainer Server. Son mode par défaut est toujours `prepare`, même si une connexion Portainer est déjà configurée : il génère les Compose, les variables et un manifeste sous `DATA_DIR/deployments/`, sans contacter Portainer ni démarrer les applications.

Trois modes sont disponibles : `prepare` (préparation locale), `direct` (déploiement immédiat dans Portainer Server) et l'importation différée depuis une machine d'administration avec `profiles/common/portainer-import.py`.

Le flux complet, les contrôles d'identité de la VM, l'export sans secrets et les limites techniques sont décrits dans [la documentation d'importation Portainer](docs/PORTAINER_IMPORT_DIFFERE.md) et [le guide des outils communs](profiles/common/README.md).

