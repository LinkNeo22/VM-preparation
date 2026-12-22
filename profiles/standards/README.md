# Profil standard

Ce dossier regroupe les scripts communs de préparation d'une VM Debian, indépendamment de son futur rôle.

## Script actuel

- `prepare-vm-debian.sh` : copie de référence du script générique de préparation (Debian 12 et 13).

Il prépare le système, les outils essentiels, Docker en option, Portainer Agent, les montages NFS et QEMU Guest Agent. Il ne déploie pas les applications propres aux profils métier.

## Compatibilité temporaire

Le dépôt conserve également `/prepare-vm-debian.sh` à sa racine : l'installateur, le workflow de validation et le workflow de publication utilisent encore ce chemin. Le fichier présent ici est donc une copie synchronisée à ce stade, et non un remplacement du point d'entrée historique.

Lors d'une évolution ultérieure, les workflows et l'installateur pourront être adaptés pour faire de ce dossier l'emplacement canonique, puis supprimer la duplication en toute sécurité.
