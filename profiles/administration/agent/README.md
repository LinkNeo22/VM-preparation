# Portainer Agent sur une VM distante

Ce sous-profil installe le Portainer Agent standard sur **une VM Docker distante**. Il ne doit pas être exécuté sur la VM centrale qui héberge Portainer Server.

## Pourquoi un bootstrap local ?

L'Agent fournit précisément le canal par lequel Portainer Server administre le moteur Docker distant. Il ne peut donc pas être importé via l'instance Portainer qu'il doit rendre accessible. Son déploiement local constitue une exception de bootstrap, activée uniquement avec `--install`. Le comportement par défaut prépare et valide les fichiers sans démarrer de conteneur.

## Pré-requis

- Debian 12 ou 13.
- Accès root ou sudo.
- Standards terminé (sinon le script propose de l'exécuter).
- Docker Engine actif en mode rootful et plugin Compose V2 ; les installations rootless ne sont pas couvertes par ce bootstrap.
- SELinux désactivé ou en mode permissif ; le script refuse le mode Enforcing plutôt que d'ajouter automatiquement `--privileged`.
- Réseau routable entre Portainer Server et cette VM.
- Le port TCP choisi (9001 par défaut) doit être accessible **depuis Portainer Server uniquement**.

## Préparer puis installer

Sur la VM distante :

```bash
sudo bash profiles/administration/agent/install.sh \
  --data-dir /srv/portainer-agent \
  --bind <IPv4_LAN_DE_LA_VM_DISTANTE>
```

La commande détecte le répertoire Docker des volumes à partir de `docker info`. Si Docker utilise un chemin non standard, le préciser avec `--docker-volumes-dir`. Le port publié par défaut est TCP 9001 ; le changer avec `--port` si nécessaire.

Le script génère `compose.yaml` et `.env` dans le dossier choisi, protège le fichier d'environnement en mode 0600 et valide le Compose. Il ne modifie pas le pare-feu, n'active pas l'API Docker TCP et ne monte pas la racine complète de l'hôte. Le socket Docker donne toutefois à l'Agent des privilèges équivalents à root : ne jamais rendre ce port accessible depuis Internet.

Démarrer explicitement l'Agent :

```bash
sudo bash profiles/administration/agent/install.sh \
  --data-dir /srv/portainer-agent \
  --bind <IPv4_LAN_DE_LA_VM_DISTANTE> \
  --install
```

Sans `--bind`, le script exige une confirmation explicite avec `--allow-all-interfaces` ; cela publie le port sur toutes les interfaces. Aucun nom de domaine ni aucune adresse IP n'est codé en dur.

## Ajouter l'environnement dans Portainer Server

Dans Portainer Server :

1. Ouvrir **Environments → Add environment**.
2. Choisir **Docker Standalone**, puis **Agent**.
3. Donner un nom descriptif à l'environnement.
4. Saisir l'adresse de l'Agent sous la forme `<IPv4_LAN_DE_LA_VM_DISTANTE>:<PORT_AGENT>`, sans préfixe `https://`. Utiliser le port choisi avec `--port` (9001 par défaut).
5. Cliquer sur **Connect**.

La connexion Agent utilise HTTPS avec un certificat généré par l'Agent. L'Agent standard doit être joignable depuis Portainer Server sur le port TCP choisi. Restreindre les règles de pare-feu et les ACL à la VM Administration. Le projet ne modifie pas le pare-feu automatiquement.

L'Agent standard applique une protection de première connexion : le premier serveur Portainer qui le revendique est autorisé. Pour l'image `portainer/agent:lts` utilisée ici, `AGENT_SECRET_TIMEOUT` vaut 72 heures par défaut lorsqu'il n'est pas défini. Un Agent non revendiqué peut donc rester en attente jusqu'à cette durée. Préparer Portainer Server et restreindre strictement l'accès réseau pendant cette période ; ne pas présenter ce délai comme une fenêtre de cinq minutes. La configuration standard du projet ne définit pas de `AGENT_SECRET` personnalisé. Si ton Portainer Server a été configuré avec un secret partagé, ne pas utiliser cette procédure telle quelle : l'Agent doit recevoir exactement le même secret de manière sécurisée. Cette option sera ajoutée dans une évolution dédiée plutôt que de faire passer le secret en argument de ligne de commande.

## Contrôle et limites

```bash
sudo bash profiles/administration/agent/check.sh
```

Le contrôle local vérifie le Compose et l'état du conteneur. Il ne peut pas confirmer que Portainer Server a correctement revendiqué l'Agent ; vérifier l'état de connexion dans l'interface Portainer.

Cette variante Agent autonome est considérée par la documentation Portainer comme une option historique et ne fournit pas les fonctions Edge ni les politiques Edge. Pour une VM derrière NAT, un réseau non routable ou sans port entrant accessible, préférer Edge Agent. Son enrôlement dépend de clés et paramètres générés par l'assistant Portainer et sera traité comme une intégration distincte.

## Mise à jour et retour arrière

L'image est référencée par le canal `lts`. Pour mettre à jour, sauvegarder les fichiers de configuration, puis exécuter :

```bash
sudo docker compose --project-name vm-preparation-portainer-agent \
  --env-file /srv/portainer-agent/.env \
  -f /srv/portainer-agent/compose.yaml pull
sudo docker compose --project-name vm-preparation-portainer-agent \
  --env-file /srv/portainer-agent/.env \
  -f /srv/portainer-agent/compose.yaml up -d
```

Adapter les chemins à ceux choisis lors de la préparation. Pour arrêter l'Agent sans supprimer ses fichiers :

```bash
sudo docker compose --project-name vm-preparation-portainer-agent \
  --env-file /srv/portainer-agent/.env \
  -f /srv/portainer-agent/compose.yaml down
```

Ne pas supprimer le dossier de configuration avant d'avoir retiré ou réaffecté l'environnement dans Portainer Server.
