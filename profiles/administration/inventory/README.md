# Inventaire des VM et des profils

L'inventaire est une fonction locale du profil Administration, indépendante de l'hyperviseur. Proxmox est pris en charge comme valeur de métadonnée, mais il n'est ni obligatoire ni requis. Les VM sous VMware, Hyper-V, libvirt/KVM, VirtualBox, cloud, autre environnement ou sans hyperviseur identifié peuvent aussi être répertoriées.

## Données conservées

Chaque entrée peut contenir un identifiant stable, nom, rôle, hyperviseur (facultatif), nœud et identifiant de VM, adresse de gestion facultative, système d'exploitation, état déclaré, profils installés, tags et notes.

Les champs réseau et hyperviseur sont facultatifs. L'outil n'effectue aucune découverte réseau, aucun appel à un hyperviseur et aucune connexion distante. Il ne stocke aucun mot de passe, jeton API, clé privée ou secret.

## Utilisation

Le fichier par défaut est DATA_DIR/inventory/vms.json (DATA_DIR vaut /var/lib/vm-preparation/administration si non précisé). Les permissions du fichier sont 0600 et celles du dossier 0700. Les écritures sont atomiques et verrouillées.

```bash
python3 profiles/administration/inventory.py --data-dir /srv/administration list

python3 profiles/administration/inventory.py --data-dir /srv/administration add \
  --id vm-media --name "VM Multimédia" --role divertissement \
  --provider proxmox --hypervisor-node "<noeud>" --vm-id "<ID_VM>" \
  --profiles divertissement --status unknown

python3 profiles/administration/inventory.py --data-dir /srv/administration update vm-media \
  --address "<adresse facultative>" --status online --tags production,media

python3 profiles/administration/inventory.py --data-dir /srv/administration show vm-media
python3 profiles/administration/inventory.py --data-dir /srv/administration remove vm-media --confirm
```

La commande remove retire uniquement l'entrée de l'inventaire local ; elle ne supprime, n'arrête et ne modifie jamais la VM.

## Évolution prévue

L'inventaire est la source de référence pour les futures fonctions d'orchestration. Les connecteurs hyperviseurs seront des adaptateurs optionnels et séparés : Proxmox VE via API officielle et droits limités, autres hyperviseurs via leurs API/agents disponibles. Le mode manuel/générique reste disponible en permanence.

Une VM peut être administrée par Portainer pour ses conteneurs même si son hyperviseur n'est pas connecté. Le script `../portainer-agents.py` découvre les Agents déjà déployés et les rattache à Portainer Server ; il ne modifie pas les VM. L'inventaire ne confond pas l'état de la VM, l'état de son agent d'administration et l'état de ses conteneurs.
