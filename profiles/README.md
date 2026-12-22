# Scripts de profils de VM

Ce répertoire accueille les scripts qui configurent une VM selon son rôle, **après** la préparation Debian générique effectuée par `prepare-vm-debian.sh`.

La préparation de base reste indépendante des profils : elle installe et configure les éléments communs du système. Les scripts de ce répertoire installent ou configurent uniquement les services propres à un rôle.

## Organisation prévue

Chaque profil disposera de son propre sous-répertoire :

```text
profiles/
├── README.md
├── divertissement/
│   └── install.sh
├── productivite/
│   └── install.sh
├── serveur-jeux/
│   └── install.sh
├── interface/
│   └── install.sh
└── reseau/
    └── install.sh
```

Ces noms constituent une première organisation basée sur les rôles envisagés. Un profil ne sera ajouté que lorsque ses services et ses choix techniques auront été définis.

## Conventions des futurs scripts

- Être compatible avec les versions Debian prises en charge par le projet (Debian 12 et 13), ou annoncer explicitement une restriction.
- Fournir `--help` et, si pertinent, un mode de diagnostic sans modification.
- Vérifier les privilèges root, les dépendances, l'espace disque et la connectivité nécessaire avant toute installation.
- Être relançable sans créer de doublons ni écraser silencieusement une configuration existante.
- Demander confirmation avant toute opération destructive ou remplacement d'un service.
- Ne contenir aucun mot de passe, jeton ou secret en dur.
- Journaliser les opérations et afficher clairement les erreurs.
- Documenter les ports, volumes, ressources, dépendances et opérations de sauvegarde nécessaires.
- Ne pas supposer d'adresse IP, de partage NFS, de chemin ou de matériel qui n'a pas été fourni explicitement.

## Utilisation

Les scripts de profils sont indépendants. Ils ne seront pas exécutés automatiquement par le préparateur Debian. Le choix du profil et son lancement seront documentés une fois les premiers scripts implémentés.

## État

Répertoire initial créé. Les sous-répertoires et scripts d'installation seront ajoutés progressivement après validation du contenu de chaque profil.
