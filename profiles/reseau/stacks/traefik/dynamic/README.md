# Configuration dynamique Traefik

Ce dossier est monté en lecture seule dans la stack Traefik. Ajoutez ici les
fichiers YAML de routes, services, middlewares et certificats TLS.

Aucun nom d'hôte, domaine, certificat ou backend n'est préconfiguré : ils
doivent être fournis par l'administrateur. Le tableau de bord est activé dans
Traefik mais n'est pas exposé par une route publique par défaut.

Les modifications doivent être effectuées sur les fichiers de l'hôte puis
Traefik les recharge automatiquement. Ne placez pas de secrets en clair dans
un dépôt Git.
