# Scripts de profils de VM

Ce répertoire contient les profils spécialisés à exécuter après le socle commun standards/.

## Profils disponibles

- [Divertissement](divertissement/README.md) : Jellyfin, Navidrome, Audiobookshelf et Kavita, déployés automatiquement comme quatre stacks Portainer indépendantes via l'API officielle.

## Organisation

~~~text
profiles/
├── standards/
│   ├── README.md
│   └── prepare-vm-debian.sh
└── divertissement/
    ├── install.sh
    ├── configure.sh
    ├── check.sh
    ├── portainer.sh
    ├── .env.example
    ├── README.md
    ├── lib/
    │   └── portainer-api.sh
    └── stacks/
        ├── jellyfin/compose.yaml
        ├── navidrome/compose.yaml
        ├── audiobookshelf/compose.yaml
        └── kavita/compose.yaml
~~~

Chaque profil dispose de sa documentation complète. Le socle standards prépare Debian et fournit les prérequis système communs. Les profils spécialisés vérifient le socle, installent leurs seuls outils spécifiques, configurent leur stockage et déploient les applications conteneurisées dans Portainer. Une application = une stack indépendante, modifiable depuis l'interface Portainer.
