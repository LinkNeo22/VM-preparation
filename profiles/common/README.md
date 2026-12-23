# Déploiements Portainer différés

Ce répertoire fournit le mécanisme commun utilisé par les profils spécialisés pour préparer des stacks Docker Compose sans Portainer Server, puis les importer ultérieurement.

## Architecture

- \`deployment.py prepare\` : copie les Compose générés, extrait uniquement les variables utilisées par chaque stack, construit \`stack.env\` et un manifeste versionné.
- \`verify-target.py\` : s'exécute sur la VM cible. Il vérifie l'identité de la machine, les dossiers de stockage, les fichiers montés en bind (par exemple une configuration Unbound) et les ports TCP/UDP, puis crée une preuve liée au manifeste.
- \`deployment.py export\` : crée une archive de transfert. Les valeurs secrètes de \`stack.env\` sont remplacées par des marqueurs ; aucun secret n'est inclus dans l'archive.
- \`portainer-import.py\` : depuis une machine d'administration, interroge Portainer, fait sélectionner l'endpoint, vérifie l'identité Docker, détecte les conflits et crée une stack par application via l'API Portainer officielle.

Le manifeste ne contient jamais de jeton Portainer. Le fichier local \`stack.env\` peut contenir des secrets et reçoit des permissions restrictives (0600). Ne pas le copier dans une archive ou un dépôt.

## Préparer sur la VM

Les profils spécialisés exécutent d'abord Standards. Exemple pour Divertissement (les services listés sont un exemple ; RomM peut aussi être ajouté avec ses options de stockage propres) :

\`\`\`bash
sudo bash profiles/divertissement/install.sh \
  --mode prepare \
  --services jellyfin,navidrome,audiobookshelf,kavita,immich \
  --data-dir /srv/appdata \
  --jellyfin-media-dir /srv/media/films \
  --navidrome-music-dir /srv/media/musique \
  --audiobookshelf-library-dir /srv/media/livres-audio \
  --kavita-library-dir /srv/media/livres \
  --immich-upload-dir /srv/photos/immich \
  --immich-db-dir /srv/ssd/immich-postgres \
  --immich-external-library-dir /srv/photos/archives
\`\`\`

Les chemins sont des exemples à remplacer par les chemins réels de la VM. Le script ne démarre pas les conteneurs applicatifs.

Le dossier de préparation est créé sous \`DATA_DIR/deployments/\`. Il contient \`manifest.json\`, un dossier par service, \`compose.yaml\`, \`stack.env\` et \`stack.env.example\`.

## Vérifier et exporter

Sur la VM cible, avant transfert :

\`\`\`bash
sudo python3 profiles/common/verify-target.py \
  --directory "/srv/appdata/deployments/NOM_DU_DEPLOIEMENT"
\`\`\`

Cette vérification compare le nom de VM, l'identifiant du moteur Docker et le condensat de \`/etc/machine-id\`, vérifie l'existence et la lisibilité des chemins déclarés, ainsi que les ports TCP/UDP connus pour les services. Ce contrôle ne prouve pas qu'un chemin correspondant à un point de montage réseau est effectivement monté : vérifier les montages (par exemple avec `findmnt`) sur la VM cible.

Créer ensuite l'archive expurgée :

\`\`\`bash
sudo python3 profiles/common/deployment.py export \
  --directory "/srv/appdata/deployments/NOM_DU_DEPLOIEMENT" \
  --output "/tmp/divertissement-deployment.zip"
\`\`\`

Transférer l'archive sur la machine d'administration puis la décompresser dans un dossier de travail protégé.

## Importer dans Portainer

Sur la machine d'administration :

\`\`\`bash
python3 profiles/common/portainer-import.py \
  --directory "/chemin/vers/deploiement-decompresse"
\`\`\`

Par défaut, le script demande l'URL HTTPS de Portainer, le jeton API (saisie masquée), puis l'endpoint cible. Pour une exécution directe depuis la VM cible, il accepte aussi `--url`, `--endpoint-id` et `--api-key-file` ; `--yes` confirme l'import de manière non interactive. Le jeton lu depuis le fichier est utilisé uniquement en mémoire et n'est pas écrit dans le manifeste ou l'historique.

Si le manifeste contient Kea DHCPv4, une confirmation distincte est obligatoire juste avant l'import : saisir `OUI` ou fournir `--confirm-dhcp-authority` après avoir vérifié que le DHCP du routeur et tout autre serveur du segment sont désactivés. `--yes` ne remplace jamais cette confirmation.

L'import refuse les endpoints dont le Docker Engine ID ou le nom ne correspondent pas au manifeste. Il refuse également tout nom de stack déjà présent sur l'endpoint, sauf si l'historique du même import prouve que cette stack précise (même endpoint et même ID Portainer) a été créée par ce lot. Dans ce dernier cas, son état est recontrôlé et l'import reprend les stacks restantes sans doublon. Aucune stack existante n'est mise à jour ou supprimée.

Les variables secrètes expurgées de l'archive sont demandées en saisie masquée au moment de l'import. Les variables ordinaires conservées dans l'archive sont transmises dans le champ \`Env\` de l'API Portainer.

## API et limites de vérification

L'importateur utilise les routes API Portainer :
- \`GET /api/endpoints\`
- \`GET /api/endpoints/{id}/docker/info\`
- \`GET /api/stacks\`
- \`POST /api/stacks/create/standalone/string?endpointId={id}\`

TLS est vérifié par défaut. Pour une PKI privée, fournir \`--ca-cert /chemin/ca.pem\`; aucune option ne désactive la validation TLS.

Portainer Agent expose l'API Docker, mais ne donne pas une interface générique permettant de lire l'arborescence de fichiers de l'hôte. C'est pourquoi la vérification des chemins et des ports est effectuée sur la VM via \`verify-target.py\`, puis transférée sous forme de preuve liée au manifeste. La preuve est un contrôle opérationnel, pas une signature cryptographique : transférer l'archive par un canal de confiance.

L'API Docker ne permet pas non plus de garantir à distance les permissions effectives de chaque processus applicatif. Le profil Divertissement vérifie déjà les permissions des chemins avant de générer les Compose ; la vérification locale confirme leur présence et leur lisibilité.

L'historique `import-history.json` est écrit au fur et à mesure et contient les identifiants des stacks créées, l'endpoint et l'empreinte du manifeste, jamais les valeurs des variables. Les variables de stockage `*_DIR` sont comparées aux chemins du manifeste avant tout appel de création ; une modification après vérification impose une nouvelle préparation.
