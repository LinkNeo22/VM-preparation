# Profil standard

Ce dossier regroupe les scripts communs de préparation d'une VM Debian, indépendamment de son futur rôle.

## Script actuel

- `prepare-vm-debian.sh` : copie de référence du script générique de préparation (Debian 12 et 13).

Il prépare le système, les outils essentiels, Docker en option, Portainer Agent, les montages NFS et QEMU Guest Agent. Il ne déploie pas les applications propres aux profils métier.

## Compatibilité temporaire

Le dépôt conserve également `/prepare-vm-debian.sh` à sa racine : l'installateur, le workflow de validation et le workflow de publication utilisent encore ce chemin. Le fichier présent ici est donc une copie synchronisée à ce stade, et non un remplacement du point d'entrée historique.

Lors d'une évolution ultérieure, les workflows et l'installateur pourront être adaptés pour faire de ce dossier l'emplacement canonique, puis supprimer la duplication en toute sécurité.


## Marqueur de socle terminé

Lorsque l'utilisateur choisit l'option 10 (Préparation complète) et que toutes les étapes sélectionnées se terminent correctement, le script crée `/etc/prepare-vm-debian/standards-completed`. Les profils spécialisés utilisent ce marqueur pour vérifier que le socle a été exécuté.

Le mode `--profile-bootstrap` permet à un profil spécialisé d'exécuter automatiquement la partie commune sans menu : mise à niveau Debian, outils essentiels, mises à jour automatiques et installation de Docker depuis APT Debian uniquement si Docker est absent. Le profil spécialisé demande un consentement avant cet appel ; en mode non interactif, ce consentement doit être explicite avec `--confirm-standards`. Un Docker déjà installé n'est ni remplacé ni réinstallé. Le marqueur n'est écrit qu'après vérification du daemon Docker.

Le marqueur ne remplace pas les contrôles individuels : chaque profil spécialisé vérifie aussi ses propres dépendances, notamment Docker et Portainer.
