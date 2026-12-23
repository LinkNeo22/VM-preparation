# Préparation locale et importation différée dans Portainer

## Objectif

La préparation d'une VM et le déploiement des applications sont deux opérations indépendantes. Une VM peut être préparée sans Portainer Server. Les Compose sont ensuite importés depuis une machine d'administration dans Portainer Server, qui conserve la gestion centralisée des stacks.

## Modes du profil Divertissement

- \`prepare\` : mode par défaut dans tous les cas, même si des paramètres Portainer sont déjà enregistrés. Exécute Standards, vérifie Docker/Compose, demande les paramètres et stockages, génère les Compose sélectionnés, les fichiers de variables et le manifeste. Ne contacte pas Portainer et ne démarre aucun conteneur applicatif.
- \`direct\` : option explicite qui prépare la VM, vérifie la cible et appelle le même importateur commun que le mode différé. Aucun client API parallèle n'est maintenu dans le profil.
- \`import différé\` : utilise le dossier exporté et \`profiles/common/portainer-import.py\` depuis une machine d'administration.

Options :
- \`--mode prepare\` ou \`--prepare-only\`
- \`--mode direct\` ou \`--direct\`

Les paramètres Portainer enregistrés ne changent jamais le mode par défaut : il reste `prepare`. Le déploiement immédiat doit toujours être demandé explicitement avec `--direct`.

## Flux complet

1. Sur la VM Divertissement, exécuter \`install.sh --mode prepare\` avec les chemins de stockage.
2. Repérer le dossier généré sous \`DATA_DIR/deployments/\`.
3. La préparation exécute automatiquement \`verify-target.py\` sur la VM cible ; il peut être relancé manuellement pour refaire le contrôle.
4. Exporter le dossier avec \`deployment.py export\`. L'archive ne contient aucun secret réel.
5. Transférer et décompresser l'archive sur la machine d'administration.
6. Exécuter \`portainer-import.py --directory DOSSIER\`.
7. Saisir l'URL HTTPS, le jeton API, sélectionner l'endpoint et confirmer.
8. Les stacks sont créées séparément dans Portainer. Les secrets manquants sont demandés de manière masquée.

Voir [profiles/common/README.md](../profiles/common/README.md) pour les commandes détaillées.

## Sécurité et limites

- Le manifeste versionné ne contient aucun jeton Portainer.
- Les fichiers \`stack.env\` locaux contenant des secrets sont en permissions 0600.
- L'archive d'export utilise une copie expurgée de \`stack.env\`; les secrets sont ressaisis lors de l'import.
- TLS reste activé et vérifié. Une CA privée peut être fournie explicitement.
- L'importateur refuse toute stack déjà existante qui ne correspond pas à son historique d'import. En cas d'interruption partielle, il reconnaît les stacks créées par le même import (identifiant de stack et manifeste identiques), vérifie qu'elles tournent et reprend les stacks restantes. Il ne fait ni écrasement ni suppression.
- La cible est contrôlée par nom d'hôte et identifiant Docker Engine, puis par une preuve locale liée au manifeste qui inclut le condensat de l'identité machine.
- La vérification des chemins sur l'hôte doit être exécutée sur la VM cible : l'API Portainer/Docker ne fournit pas de lecture arbitraire du système de fichiers hôte.
- L'importation via l'API crée des stacks Compose Standalone dont le contenu est enregistré dans Portainer et administrable depuis son interface.

Le format actuel du manifeste est la version 1. Toute évolution incompatible doit incrémenter \`manifest_version\`.


Le mode `direct` utilise également `profiles/common/portainer-import.py` avec `--endpoint-id`, `--api-key-file` et `--yes` lorsque la confirmation non interactive est explicitement donnée. Le profil applicatif ne contient pas de client API Portainer spécifique.


Le mode `direct` utilise également `profiles/common/portainer-import.py` avec `--endpoint-id`, `--api-key-file` et `--yes` lorsque la confirmation non interactive est explicitement donnée. Le profil applicatif ne contient pas de client API Portainer spécifique.
