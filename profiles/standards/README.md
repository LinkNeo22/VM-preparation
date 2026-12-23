# Profil standard

Ce dossier regroupe les scripts communs de préparation d'une VM Debian, indépendamment de son futur rôle.

## Script actuel

- `prepare-vm-debian.sh` : implémentation canonique du socle commun de préparation (Debian 12 et 13).

Il prépare le système, les outils essentiels, Docker en option, les montages NFS et QEMU Guest Agent. Le menu interactif propose aussi une installation facultative de Portainer Agent sur la VM courante (option 4). Cette action installe l'Agent localement ; elle ne crée pas automatiquement l'environnement dans Portainer Server et ne remplace pas son rattachement manuel. Le socle Standards n'installe jamais Portainer Server. Le profil Administration fournit le bootstrap local de Portainer Server ; la gestion et l'enrôlement centralisé des Agents distants ne sont pas automatisés par la version actuelle.

## Point d'entrée historique

Le fichier `/prepare-vm-debian.sh` à la racine est désormais un simple relais vers `profiles/standards/prepare-vm-debian.sh`. L'implémentation du socle n'est maintenue qu'à un seul endroit ; les anciens appels et workflows conservent leur compatibilité.


## Marqueur de socle terminé

Lorsque l'utilisateur choisit l'option 10 (Préparation complète) et que toutes les étapes sélectionnées se terminent correctement, le script crée `/etc/prepare-vm-debian/standards-completed`. Les profils spécialisés utilisent ce marqueur pour vérifier que le socle a été exécuté.

Le mode `--profile-bootstrap` permet à un profil spécialisé d'exécuter automatiquement la partie commune sans menu : mise à niveau Debian, outils essentiels, mises à jour automatiques et installation de Docker depuis APT Debian uniquement si Docker est absent. Le profil spécialisé demande un consentement avant cet appel ; en mode non interactif, ce consentement doit être explicite avec `--confirm-standards`. Un Docker déjà installé n'est ni remplacé ni réinstallé. Le marqueur n'est écrit qu'après vérification du daemon Docker et du plugin Compose CLI.

Le marqueur ne remplace pas les contrôles individuels : chaque profil spécialisé vérifie ses propres dépendances. Le serveur Portainer et les Agents sont préparés séparément par le profil Portainer ; les profils applicatifs se contentent de vérifier la disponibilité de leur endpoint.
