# Préparation locale et déploiement dans Portainer

## Objectif et périmètre

Les profils spécialisés qui déploient des applications Docker/Compose utilisent le moteur commun de `profiles/common/`. La préparation d'une VM et l'import des stacks sont deux étapes distinctes : une VM peut générer et vérifier ses fichiers sans Portainer Server. L'import dans Portainer est ensuite explicite, depuis la VM cible ou depuis une machine d'administration.

Cette architecture est utilisée par les profils Divertissement et Réseau, ainsi que par les services complémentaires du profil Administration. Portainer Server lui-même fait exception : il doit être démarré localement une première fois avant de pouvoir administrer son propre environnement.

## Modes des profils applicatifs

### `prepare` — mode par défaut

Le profil :
- vérifie ou déclenche le socle Standards si son marqueur est absent ;
- vérifie Docker, Compose, les paramètres, les stockages et les ports applicables ;
- génère un Compose indépendant par application sélectionnée, les variables locales et le manifeste ;
- exécute la vérification locale de la cible via `verify-target.py`.

Ce mode ne contacte pas l'API Portainer et ne démarre aucun conteneur applicatif. Il ne nécessite donc pas de Portainer Server.

### `direct` — import immédiat explicitement demandé

Le profil prépare et vérifie le même dossier que le mode `prepare`, puis appelle `profiles/common/portainer-import.py`. Il n'existe pas de client API parallèle dans les profils. L'utilisateur fournit l'URL HTTPS, l'endpoint cible et le jeton API ; TLS reste vérifié.

Le mode direct n'est pas activé par la simple présence de paramètres Portainer enregistrés. Il doit être choisi explicitement avec `--mode direct` ou l'option équivalente documentée par le profil.

### Import différé

1. Sur la VM cible, préparer le profil en mode `prepare`.
2. Repérer le dossier généré sous `DATA_DIR/deployments/`.
3. Vérifier que la commande de préparation a terminé avec succès ; elle exécute normalement `verify-target.py` automatiquement.
4. Exporter le dossier avec `deployment.py export`.
5. Transférer l'archive par un canal de confiance vers la machine d'administration.
6. Décompresser l'archive puis exécuter `portainer-import.py --directory DOSSIER`.
7. Saisir l'URL HTTPS, le jeton API et sélectionner l'endpoint. Les secrets expurgés de l'archive sont redemandés de manière masquée.

Commandes génériques (adapter les chemins à ceux affichés par le profil) :

```bash
# Sur la VM cible
python3 profiles/common/deployment.py export \
  --directory "<dossier de déploiement>" \
  --output "<archive de transfert>.zip"

# Sur la machine d'administration, après transfert et extraction
python3 profiles/common/portainer-import.py \
  --directory "<dossier décompressé>"
```

## Particularités des profils

### Divertissement

Jellyfin est sélectionné par défaut ; Navidrome, Audiobookshelf, Kavita, Immich et RomM sont optionnels. Chaque application possède une stack indépendante. Le mode `prepare` génère les fichiers sans démarrer les applications.

### Réseau

AdGuard Home, Pi-hole et Technitium DNS sont des choix alternatifs pour le DNS principal ; Unbound, Kea DHCPv4 et le reverse proxy sont des composants complémentaires soumis à leurs propres prérequis. Kea exige les paramètres réseau fournis par l'administrateur et une confirmation spécifique attestant que tout DHCP concurrent a été désactivé. Cette confirmation reste une responsabilité humaine : le script ne peut pas prouver l'absence de tout autre serveur DHCP sur le segment.

### Administration

Portainer CE Server est démarré localement uniquement avec `--bootstrap-portainer`, car il ne peut pas être importé dans l'instance Portainer qu'il héberge avant son premier démarrage. La stack Portainer n'est donc pas envoyée au moteur d'import commun. Uptime Kuma, Beszel Hub et Dozzle sont des stacks facultatives préparées puis importées avec le moteur commun.

Le profil Administration fournit un installateur dédié de Portainer Agent à exécuter explicitement sur chaque VM distante (profiles/administration/agent/install.sh). Le mode par défaut prépare les fichiers ; l'option --install démarre l'Agent localement. L'ajout de l'environnement dans Portainer Server reste manuel et doit être vérifié dans l'interface. Standards ne propose pas de menu d'installation de l'Agent.

## Sécurité, intégrité et comportement de l'import

- Le manifeste ne contient jamais de jeton Portainer.
- Les fichiers locaux `stack.env` pouvant contenir des secrets sont protégés par des permissions restrictives (0600).
- L'archive d'export remplace les valeurs secrètes par des marqueurs ; l'import demande à nouveau ces valeurs.
- TLS est vérifié. Une autorité privée peut être fournie avec `--ca-cert` ; la validation TLS ne doit pas être désactivée.
- L'importateur compare l'identité Docker de l'endpoint à celle du manifeste et contrôle la preuve de vérification locale.
- Les chemins hôte doivent être vérifiés sur la VM cible : l'API Portainer/Docker Agent ne fournit pas de lecture arbitraire du système de fichiers de l'hôte distant.
- L'importateur refuse les collisions de stacks, sauf reprise d'un import interrompu dont l'historique prouve que la stack précise a été créée par ce même lot. Il ne met pas à jour et ne supprime pas une stack préexistante.
- Après création, l'importateur vérifie l'état des stacks/containers et conserve un historique sans valeurs secrètes.
- L'import via l'API crée des stacks Compose Standalone dont le contenu est enregistré dans Portainer et consultable/modifiable depuis son interface.
- Pour Kea DHCPv4, une confirmation distincte est demandée juste avant l'import. `--yes` ne remplace pas `--confirm-dhcp-authority`.

Le format actuel du manifeste est la version 1. Toute évolution incompatible doit incrémenter `manifest_version` et mettre à jour les tests et cette documentation.

## Références

- [Moteur commun et commandes détaillées](../profiles/common/README.md)
- [Profil Administration](../profiles/administration/README.md)
- [Profil Divertissement](../profiles/divertissement/README.md)
- [Profil Réseau](../profiles/reseau/README.md)
- [Règles de création des profils](REGLES_CREATION_PROFILS.md)
