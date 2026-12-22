# Scripts de profils de VM

Ce répertoire contient les scripts propres aux rôles des VM, après la préparation Debian générique. Le socle commun se trouve dans `standards/`.

## Profils disponibles

- [Divertissement](divertissement/README.md) : quatre stacks Portainer indépendantes (Jellyfin, Navidrome, Audiobookshelf et Kavita).

## Organisation

```text
profiles/
├── standards/
│   ├── README.md
│   └── prepare-vm-debian.sh
└── divertissement/
    ├── install.sh
    ├── configure.sh
    ├── check.sh
    ├── .env.example
    ├── README.md
    └── stacks/
        ├── jellyfin/compose.yaml
        ├── navidrome/compose.yaml
        ├── audiobookshelf/compose.yaml
        └── kavita/compose.yaml
```

Chaque profil dispose de sa documentation. Les services conteneurisés sont déployés dans Portainer ; chaque application doit disposer de sa propre stack afin de permettre une exploitation indépendante. Les scripts préparent les fichiers et contrôlent les prérequis, sans déployer silencieusement les stacks.
