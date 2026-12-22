# Scripts de profils de VM

Ce répertoire contient les scripts propres aux rôles des VM, après la préparation Debian générique. Le socle commun se trouve dans `standards/`.

## Profils disponibles

- [Divertissement](divertissement/README.md) : stack Portainer avec Jellyfin par défaut, Navidrome, Audiobookshelf et Kavita en option.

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
    ├── compose.yaml
    ├── .env.example
    └── README.md
```

Les profils restent indépendants et ne sont pas exécutés automatiquement par le préparateur standard. Chaque profil doit documenter prérequis, dépendances, ports, sauvegardes, vérifications et procédure de retour arrière.

Pour les services conteneurisables, Portainer est la méthode de déploiement privilégiée. Les scripts de profil préparent les fichiers et contrôlent les prérequis ; ils ne réinstallent pas une instance Docker/Portainer existante et ne déploient pas silencieusement des stacks.
