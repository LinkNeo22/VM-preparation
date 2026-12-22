# Scripts de profils de VM

Ce répertoire contient les scripts propres aux rôles des VM, après la préparation Debian générique. Le socle commun se trouve dans \`standards/\`.

## Profils disponibles
- [Divertissement](divertissement/README.md) : Jellyfin par défaut, Navidrome, Audiobookshelf et Kavita en option.

## Organisation
\`\`\`text
profiles/
├── standards/
│   ├── README.md
│   └── prepare-vm-debian.sh
└── divertissement/
    ├── install.sh
    └── README.md
\`\`\`

Les profils restent indépendants et ne sont pas exécutés automatiquement par le préparateur standard. Chaque profil doit documenter prérequis, dépendances, ports, sauvegardes et vérifications.
