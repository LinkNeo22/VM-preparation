# Scripts de profils de VM

Ce répertoire contient les profils spécialisés. Le sélecteur install-profile.sh présente les profils disponibles et lance leur installateur. Le socle commun standards/ est déclenché automatiquement par un profil spécialisé si son marqueur de réussite est absent.

## Profils disponibles

- [Administration](administration/README.md) : Portainer CE Server, Uptime Kuma, Beszel Hub et Dozzle. Portainer Server est initialisé localement ; les services facultatifs sont importés dans Portainer comme stacks indépendantes.
- [Divertissement](divertissement/README.md) : Jellyfin, Navidrome, Audiobookshelf, Kavita, Immich et RomM, chacun dans une stack Portainer indépendante.

## Organisation

~~~text
profiles/
├── install-profile.sh
├── common/
│   ├── README.md
│   ├── deployment.py
│   ├── verify-target.py
│   ├── portainer-import.py
│   ├── portainer_api.py
│   └── tests/
├── standards/
│   ├── README.md
│   └── prepare-vm-debian.sh
├── administration/
│   ├── install.sh
│   ├── configure.sh
│   ├── check.sh
│   ├── README.md
│   └── stacks/
│       ├── portainer/compose.yaml
│       ├── uptime-kuma/compose.yaml
│       ├── beszel-hub/compose.yaml
│       └── dozzle/compose.yaml
└── divertissement/
    ├── install.sh
    ├── configure.sh
    ├── check.sh
    ├── README.md
    └── stacks/
~~~

Chaque profil spécialisé exécute Standards avant ses opérations spécifiques. Administration fournit le plan de contrôle Portainer et des outils de supervision ; Divertissement fournit les applications multimédias. Les profils réutilisent le moteur commun pour préparer et importer les stacks, avec une stack indépendante par application. Le mode normal prépare localement les Compose ; le démarrage initial de Portainer Server est une exception explicite de bootstrap.

## Lancer un profil

Lister les profils :

~~~bash
bash profiles/install-profile.sh --list-profiles
~~~

Lancer Administration :

~~~bash
sudo bash profiles/install-profile.sh --profile administration
~~~

Lancer Divertissement :

~~~bash
sudo bash profiles/install-profile.sh --profile divertissement
~~~

Sans option --profile, le sélecteur affiche un menu interactif. Les options après le nom du profil sont transmises à son installateur.
