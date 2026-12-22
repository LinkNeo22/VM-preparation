# Scripts de profils de VM

Ce répertoire contient les profils spécialisés. Le sélecteur install-profile.sh présente les profils disponibles et lance leur installateur. Le socle commun standards/ est déclenché automatiquement par un profil spécialisé si son marqueur de réussite est absent.

## Profils disponibles

- [Divertissement](divertissement/README.md) : Jellyfin, Navidrome, Audiobookshelf et Kavita, déployés automatiquement comme quatre stacks Portainer indépendantes via l'API officielle.

## Organisation

~~~text
profiles/
├── install-profile.sh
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

## Lancer un profil

Lister les profils :

~~~bash
bash profiles/install-profile.sh --list-profiles
~~~

Lancer le profil Divertissement et transmettre ses paramètres :

~~~bash
sudo bash profiles/install-profile.sh --profile divertissement \\
  --portainer-url https://portainer.lan:9443 --endpoint-id 2
~~~

Sans option --profile, le sélecteur affiche un menu interactif. Les options après le nom du profil sont transmises à son installateur.
