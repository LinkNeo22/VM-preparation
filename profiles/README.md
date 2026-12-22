# Scripts de profils de VM

Ce répertoire accueille les scripts qui configurent une VM selon son rôle, **après** la préparation Debian générique.

La préparation commune se trouve dans `standards/`. Les autres sous-répertoires contiennent les scripts propres aux rôles des VM.

## Organisation

```text
profiles/
├── README.md
├── standards/
│   ├── README.md
│   └── prepare-vm-debian.sh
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

Les profils spécialisés seront ajoutés lorsque leurs services et choix techniques auront été définis.

## Conventions des futurs scripts

- Compatibilité Debian 12 et 13, ou restriction explicitement documentée.
- Aide `--help` et, si pertinent, diagnostic sans modification.
- Vérification des privilèges, dépendances, espace disque et connectivité avant installation.
- Exécution relançable sans doublons ni écrasement silencieux.
- Confirmation avant toute opération destructive.
- Aucun secret en dur.
- Journalisation claire des opérations et erreurs.
- Documentation des ports, volumes, ressources, dépendances et sauvegardes.

Les scripts de profils sont indépendants et ne seront pas exécutés automatiquement par le préparateur standard.
