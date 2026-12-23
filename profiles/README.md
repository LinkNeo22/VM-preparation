# Scripts de profils de VM

Ce répertoire contient les profils spécialisés. Le sélecteur install-profile.sh présente les profils disponibles et lance leur installateur. Le socle commun standards/ est déclenché automatiquement par un profil spécialisé si son marqueur de réussite est absent.

## Profils disponibles

- [Administration](administration/README.md) : Portainer CE Server, Uptime Kuma, Beszel Hub et Dozzle ; centralisation des environnements Docker et supervision.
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
├── standards/
│   ├── README.md
│   └── prepare-vm-debian.sh
├── administration/
│   ├── README.md
│   ├── install.sh
│   ├── configure.sh
│   ├── check.sh
│   ├── inventory.py
│   ├── hypervisor-connectors.py
│   ├── inventory/
│   │   ├── README.md
│   │   ├── HYPERVISEURS.md
│   │   └── export-hyperv.ps1
│   └── stacks/
│       ├── portainer/compose.yaml
│       ├── uptime-kuma/compose.yaml
│       ├── beszel-hub/compose.yaml
│       └── dozzle/compose.yaml
├── divertissement/
│   ├── README.md
│   ├── install.sh
│   ├── configure.sh
│   ├── check.sh
│   ├── .env.example
│   └── stacks/
│       ├── jellyfin/compose.yaml
│       ├── navidrome/compose.yaml
│       ├── audiobookshelf/compose.yaml
│       ├── kavita/compose.yaml
│       ├── immich/compose.yaml
│       └── romm/compose.yaml
└── reseau/
    ├── README.md
    ├── install.sh
    ├── configure.sh
    ├── check.sh
    ├── render_kea_config.py
    ├── render_unbound_config.py
    ├── tests/
    └── stacks/
        ├── adguardhome/
        ├── kea/
        ├── nginx-proxy-manager/
        ├── pihole/
        ├── technitium/
        ├── traefik/
        └── unbound/
~~~

Chaque profil dispose de sa documentation complète. Le socle standards prépare Debian et fournit les prérequis système communs. Les profils spécialisés réutilisent Standards, configurent leurs stockages et préparent leurs applications avec le moteur commun `profiles/common/`. Administration est particulier : Portainer Server est initialisé localement avec `--bootstrap-portainer`, tandis que ses services complémentaires passent par le moteur commun. Le mode `prepare` est le mode par défaut pour les profils applicatifs et ne nécessite pas Portainer. Divertissement et Réseau proposent aussi un mode `direct` explicite ; Administration prépare ses services complémentaires pour un import différé. Le profil Administration fournit le bootstrap local de Portainer Server et les outils de supervision. Les Agents standards peuvent être préparés puis démarrés explicitement sur chaque VM distante avec profiles/administration/agent/install.sh. Leur ajout comme environnement dans Portainer Server reste manuel ; Edge Agent n'est pas encore intégré.  Une application = une stack indépendante, modifiable depuis l'interface Portainer.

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


## Inventaire des hyperviseurs

Le profil Administration propose un inventaire local utilisable manuellement, ainsi que des connecteurs facultatifs en lecture seule pour Proxmox VE, VMware vCenter et Microsoft Hyper-V. Voir [la documentation des connecteurs](administration/inventory/HYPERVISEURS.md). Aucun fournisseur n'est obligatoire ; la découverte ne modifie jamais les VM et la synchronisation demande une validation explicite.
