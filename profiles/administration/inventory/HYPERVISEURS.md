# Connecteurs hyperviseurs

Les connecteurs sont facultatifs et strictement en lecture seule. Ils alimentent l'inventaire JSON local ; ils ne pilotent jamais le cycle de vie des VM et ne remplacent pas la saisie manuelle.

## Fournisseurs

| Fournisseur | Méthode | Périmètre |
|---|---|---|
| Proxmox VE | API REST HTTPS /api2/json avec jeton API | VM QEMU et conteneurs LXC, nœud, état et ressources exposées |
| VMware vCenter | API REST vSphere /api/session et /api/vcenter/vm | VM enregistrées, état, OS invité si renseigné, hôte et ressources |
| Microsoft Hyper-V | Get-VM via le module PowerShell Hyper-V sur l'hôte Windows | VM, état, OS invité disponible, hôte et mémoire affectée |

Le connecteur VMware cible vCenter. Les hôtes ESXi autonomes sans vCenter ne sont pas encore pris en charge. Hyper-V utilise un export PowerShell local : aucun accès WinRM, compte Windows ou port distant n'est configuré par le profil Administration.

## Sécurité et limites

- Toutes les connexions API réseau utilisent HTTPS avec validation de certificat activée. Pour une PKI privée, fournir --ca-cert au format PEM. Aucun mode insecure n'existe.
- Le jeton Proxmox et le mot de passe vCenter sont demandés interactivement sans affichage et ne sont jamais écrits dans l'export ni dans l'inventaire.
- Créer un compte/jeton dédié en lecture seule avec les droits minimaux sur les pools, nœuds, VM et conteneurs à inventorier. Ne pas utiliser un compte administrateur global.
- Le secret Proxmox est saisi au prompt ; ne pas le placer dans les arguments, l'historique shell ou un fichier exporté.
- Le connecteur ne crée, ne modifie, ne démarre, n'arrête, ne migre et ne supprime aucune VM. Il n'effectue aucune découverte réseau.
- Les adresses IP des invités ne sont pas déduites. Les champs adresse, rôle, profils, tags et notes saisis manuellement sont préservés.
- Une synchronisation ne supprime jamais les entrées absentes de la source. Une VM renommée est actualisée si sa clé fournisseur/hyperviseur/ID reste stable.
- La première version n'importe pas les réseaux virtuels, datastores, snapshots, templates, clusters, disques détaillés ni relations de dépendance. Elle ne synchronise pas NetBox.

## Proxmox VE

Créer un jeton API dédié en lecture seule et limiter son ACL aux ressources nécessaires. Le jeton doit être fourni au format utilisateur@realm!nom-du-token. Exemple :

~~~bash
python3 profiles/administration/hypervisor_connectors.py \
  --data-dir /srv/administration proxmox \
  --url "https://<HOTE_PROXMOX>:8006" \
  --token-id "<UTILISATEUR>@<REALM>!<JETON>" \
  --ca-cert "<CHEMIN_CA_PEM>" > proxmox-export.json
~~~

Omettre --ca-cert si le certificat est signé par une autorité déjà approuvée par le système. Le secret du jeton est demandé sans affichage.

## VMware vCenter

Utiliser un compte vCenter dédié avec un rôle de lecture seule limité à l'inventaire visé :

~~~bash
python3 profiles/administration/hypervisor_connectors.py \
  --data-dir /srv/administration vmware \
  --url "https://<VCENTER>" \
  --username "<COMPTE_VCENTER>" \
  --ca-cert "<CHEMIN_CA_PEM>" > vmware-export.json
~~~

Le mot de passe est demandé de manière masquée. Sans --username, le compte est demandé interactivement.

## Microsoft Hyper-V

Sur l'hôte Windows Hyper-V, depuis PowerShell avec le module Hyper-V disponible :

~~~powershell
.\profiles\administration\inventory\export-hyperv.ps1 -OutputPath .\hyperv-export.json
~~~

Transférer ensuite le fichier JSON par un canal de confiance vers la machine Administration. Le script appelle uniquement Get-VM et écrit un export ; il ne modifie pas l'hôte ni les machines virtuelles.

## Prévisualiser puis appliquer

Toutes les sources produisent le même format JSON versionné. Commencer par une simulation :

~~~bash
python3 profiles/administration/hypervisor_connectors.py \
  --data-dir /srv/administration import-json --input ./proxmox-export.json
~~~

Puis appliquer explicitement :

~~~bash
python3 profiles/administration/hypervisor_connectors.py \
  --data-dir /srv/administration import-json --input ./proxmox-export.json --apply
~~~

L'import est verrouillé et atomique. Il rapproche les VM par le triplet fournisseur + URL/nom d'hyperviseur + identifiant natif. Il actualise uniquement les métadonnées gérées par la source (nom, fournisseur, hyperviseur, nœud, identifiant, OS, état et ressources découvertes). Les informations manuelles (adresse, rôle, profils, tags et notes) sont conservées. Les entrées non retournées par la source ne sont jamais supprimées ni marquées hors ligne automatiquement.

## Vérification

~~~bash
python3 profiles/administration/inventory.py --data-dir /srv/administration list
python3 profiles/administration/inventory.py --data-dir /srv/administration show <ID_LOCAL>
~~~

L'inventaire manuel continue de fonctionner sans connecteur et reste compatible avec libvirt, VirtualBox, cloud, autre ou sans hyperviseur.
