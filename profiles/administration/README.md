# Profil Administration

## Objectif

Le profil Administration prépare une VM Debian destinée à centraliser la gestion des autres VM, de leurs profils et de leurs services. Il étend obligatoirement Standards. Il ne regroupe pas les applications métier des autres profils : il les pilote à distance.

## Périmètre fonctionnel

1. **Inventaire des VM et profils** : référencer les machines, leur rôle, l'hyperviseur éventuel, leur identifiant, leur adresse facultative, leur système, leur état déclaré et les profils installés.
2. **Gestion des conteneurs** : Portainer centralise les environnements Docker et les stacks des profils.
3. **Supervision** : disponibilité et ressources des hôtes ; diagnostic des services et journaux.
4. **Maintenance** : contrôles, préparation des mises à jour, sauvegarde des configurations et suivi des opérations.
5. **Transfert de préparation** : recevoir temporairement et sûrement les archives produites par les autres profils, puis les soumettre à validation avant import.

## Indépendance vis-à-vis de l'hyperviseur

Le profil n'exige pas Proxmox. Il doit rester utilisable avec Proxmox VE, VMware, Hyper-V, libvirt/KVM, VirtualBox, un fournisseur cloud ou sans intégration hyperviseur (gestion manuelle des VM).

L'intégration à Proxmox sera un adaptateur facultatif, jamais une dépendance du cœur. Les autres hyperviseurs pourront être ajoutés sous forme d'adaptateurs séparés. En l'absence d'API, l'inventaire manuel et la gestion Docker via Portainer restent disponibles.

## Inventaire

Voir [Inventaire des VM et des profils](inventory/README.md). L'outil inventory.py conserve les données localement dans DATA_DIR/inventory/vms.json. Les champs hyperviseur et adresse sont facultatifs. Aucun secret d'accès n'est stocké. Les commandes add, list, show, update et remove --confirm gèrent les entrées. Le retrait d'une entrée n'effectue aucune action sur la VM réelle.

## Services

| Service | Rôle | Statut |
|---|---|---|
| Portainer CE Server | Gestion centralisée des environnements Docker et stacks | Principal |
| Portainer Agent / Edge Agent | Relier les VM distantes à Portainer selon la topologie réseau | À déployer sur les VM concernées |
| Uptime Kuma | Disponibilité des VM et services | Facultatif |
| Beszel Hub | Ressources des VM via agents | Facultatif |
| Dozzle | Journaux Docker accessibles | Facultatif |

Ces services sont des outils de pilotage et non des applications métiers. Les agents distants doivent être installés sur les VM cibles et limités au réseau d'administration.

## Limites et sécurité

- Portainer gère les conteneurs, pas le cycle de vie des VM hyperviseur.
- L'inventaire actuel est local et manuel ; il ne découvre pas automatiquement les VM et ne contacte aucun hyperviseur.
- Les intégrations hyperviseur et l'orchestration distante seront facultatives, authentifiées, avec droits minimaux et confirmations pour les actions sensibles.
- Les secrets API ne doivent jamais être écrits dans l'inventaire, les logs ou les exports.
- Les adresses et noms d'hôtes sont saisis à l'exécution ou dans l'inventaire ; aucune valeur réseau n'est codée en dur.
- Aucun port d'administration ne doit être exposé directement sur Internet.

## Préparer et démarrer

Le comportement par défaut reste la préparation locale des stacks. Le démarrage de Portainer Server doit être une action explicite et limitée à son bootstrap initial. Les autres stacks restent indépendantes et peuvent être importées via le moteur commun.
