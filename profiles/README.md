# Scripts de profils de VM

Ce répertoire contient les profils spécialisés. Le sélecteur install-profile.sh présente les profils disponibles et lance leur installateur. Le socle commun standards/ est déclenché automatiquement par un profil spécialisé si son marqueur de réussite est absent.

## Profils disponibles

- [Administration](administration/README.md) : Portainer CE Server, NetBox, Uptime Kuma, Beszel Hub et Dozzle ; centralisation des environnements Docker et supervision.
- [Divertissement](divertissement/README.md) : Jellyfin par défaut ; Navidrome, Audiobookshelf, Kavita et Immich en option, chacun dans une stack Portainer indépendante.
- [Réseau](reseau/README.md) : services facultatifs AdGuard Home, Pi-hole ou Technitium DNS (un DNS principal), Unbound (récursif), Kea DHCPv4, Nginx Proxy Manager ou Traefik (un reverse proxy), avec préparation, import différé ou direct dans Portainer.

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
│       ├── test_deployment.py
│       └── test_importer.py
├── standards/
│   ├── README.md
│   └── prepare-vm-debian.sh
├── administration/
│   ├── install.sh
│   ├── configure.sh
│   ├── check.sh
│   ├── README.md
│   ├── agent/
│   │   ├── install.sh
│   │   ├── check.sh
│   │   ├── compose.yaml
│   │   └── README.md
│   └── stacks/
│       ├── portainer/compose.yaml
│       ├── uptime-kuma/compose.yaml
│       ├── beszel-hub/compose.yaml
│       └── dozzle/compose.yaml
├── reseau/
│   ├── install.sh
│   ├── configure.sh
│   ├── check.sh
│   ├── render_unbound_config.py
│   ├── render_kea_config.py
│   ├── README.md
│   ├── stacks/kea/compose.yaml
│   └── tests/test_kea_config.py
│   └── stacks/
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
        ├── kavita/compose.yaml
        └── immich/compose.yaml
~~~

Chaque profil dispose de sa documentation complète. Le socle standards prépare Debian et fournit les prérequis système communs. Les profils spécialisés réutilisent Standards, configurent leurs stockages et préparent leurs applications avec le moteur commun `profiles/common/`. Le mode `prepare` est le mode par défaut et ne nécessite pas Portainer. Les stacks sont ensuite importées dans Portainer par l'outil commun, ou via le mode `direct` explicite. Le profil Administration fournit le Portainer Server central et les outils de supervision ; les Agents standards sont installés explicitement sur les VM distantes avec `profiles/administration/agent/install.sh`.  Une application = une stack indépendante, modifiable depuis l'interface Portainer.

## Lancer un profil

Lister les profils :

~~~bash
bash profiles/install-profile.sh --list-profiles
~~~

Lancer le profil Administration :

~~~bash
sudo bash profiles/install-profile.sh --profile administration
~~~

Lancer le profil Réseau :

~~~bash
sudo bash profiles/install-profile.sh --profile reseau
~~~

Lancer le profil Divertissement et transmettre ses paramètres :

~~~bash
sudo bash profiles/install-profile.sh --profile divertissement
~~~

Sans option --profile, le sélecteur affiche un menu interactif. Les options après le nom du profil sont transmises à son installateur.
