# Inventaire des VM et des profils

L'inventaire local du profil Administration reste indépendant de l'hyperviseur. Les entrées peuvent être créées ou modifiées manuellement, sans connexion à un fournisseur. Des connecteurs facultatifs permettent aussi de découvrir Proxmox VE, VMware vCenter et Microsoft Hyper-V.

## Données conservées

Chaque entrée peut contenir un identifiant local stable, un nom, un rôle, le fournisseur, l'URL ou le nom de l'hyperviseur, son nœud, l'identifiant natif de la VM, une adresse de gestion facultative, le système d'exploitation, l'état, les profils installés, des tags et des notes. Les connecteurs peuvent ajouter des informations de ressources et la date de dernière découverte.

L'inventaire ne stocke aucun mot de passe, jeton API, clé privée ou secret. Les champs réseau, rôle, profils, tags et notes restent facultatifs.

## Utilisation manuelle

Le fichier par défaut est DATA_DIR/inventory/vms.json (DATA_DIR vaut /var/lib/vm-preparation/administration si non précisé). Les permissions du fichier sont 0600 et celles du dossier 0700. Les écritures sont atomiques et verrouillées.

~~~bash
python3 profiles/administration/inventory.py --data-dir /srv/administration list

python3 profiles/administration/inventory.py --data-dir /srv/administration add \
  --id vm-media --name "VM Multimédia" --role divertissement \
  --provider proxmox --hypervisor "https://<HOTE_PROXMOX>:8006" \
  --hypervisor-node "<noeud>" --vm-id "qemu:<ID_VM>" \
  --profiles divertissement --status unknown

python3 profiles/administration/inventory.py --data-dir /srv/administration update vm-media \
  --address "<adresse facultative>" --status online --tags production,media

python3 profiles/administration/inventory.py --data-dir /srv/administration show vm-media
python3 profiles/administration/inventory.py --data-dir /srv/administration remove vm-media --confirm
~~~

La commande remove retire uniquement l'entrée de l'inventaire local ; elle ne supprime, n'arrête et ne modifie jamais la VM.

## Connecteurs hyperviseurs

Voir [Connecteurs Proxmox, VMware et Hyper-V](HYPERVISEURS.md) pour les prérequis, droits API minimaux, commandes de découverte et procédure de synchronisation. Les connecteurs sont optionnels et en lecture seule. La simulation d'import est le comportement par défaut ; l'écriture exige l'option --apply. Les entrées manquantes de la source ne sont jamais supprimées automatiquement.

Une VM peut être administrée par Portainer pour ses conteneurs même si son hyperviseur n'est pas connecté. Le script ../portainer-agents.py découvre les Agents déjà déployés et les rattache à Portainer Server ; il ne modifie pas les VM. L'inventaire ne confond pas l'état de la VM, l'état de son agent d'administration et l'état de ses conteneurs.
