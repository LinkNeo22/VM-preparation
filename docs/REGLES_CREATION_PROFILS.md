RÈGLES DE CRÉATION DES PROFILS
===============================

1. OBJECTIF ET PÉRIMÈTRE
------------------------
Ce document définit les règles obligatoires à respecter pour concevoir,
ajouter, modifier et maintenir un profil de préparation de VM Debian dans
VM-preparation.

Un profil représente un ensemble cohérent de services et de configurations
destiné à un usage précis (Docker, DNS, supervision, stockage, etc.).

Les profils doivent être sélectionnables indépendamment et, lorsque cela a
du sens, cumulables avec d'autres profils.

2. STRUCTURE OBLIGATOIRE
------------------------
Chaque profil doit disposer de son propre dossier sous `profiles/`, à la
racine du dépôt.

Le nom du dossier doit être explicite, stable, en minuscules et utiliser
des tirets si nécessaire.

Structure de référence :

profiles/
  nom-du-profil/
    install.sh
    configure.sh
    check.sh
    README.md

Les fichiers peuvent être adaptés aux besoins réels du profil, mais chaque
dossier doit obligatoirement contenir :
- un mécanisme d'installation ;
- un mécanisme de configuration, si une configuration est nécessaire ;
- un mécanisme de vérification ;
- un README.md décrivant complètement le profil.

Ne pas créer de fichiers vides ou de scripts fictifs uniquement pour
respecter l'arborescence. Si une étape est inutile, l'expliquer dans le
README.md et adapter la structure de façon cohérente.

3. RESPONSABILITÉ DES SCRIPTS
-----------------------------
- install.sh : installe les paquets et composants requis par le profil.
- configure.sh : applique la configuration propre au profil.
- check.sh : vérifie la présence, l'état et le fonctionnement des composants.
- README.md : documente l'utilisation, les prérequis et le comportement.

Les scripts doivent :
- être compatibles avec les versions Debian prises en charge par le projet ;
- utiliser Bash et respecter les conventions du dépôt ;
- détecter les erreurs et retourner un code de sortie adapté ;
- afficher des messages compréhensibles et journaliser les opérations ;
- vérifier les privilèges nécessaires avant toute opération privilégiée ;
- éviter les valeurs sensibles codées en dur ;
- ne jamais écraser silencieusement une configuration existante ;
- être idempotents autant que possible : une seconde exécution ne doit pas
  provoquer de doublons ni dégrader une installation existante ;
- ne pas effectuer de suppression destructive sans confirmation explicite.

4. INTÉGRATION AU SOCLE COMMUN
------------------------------
- Réutiliser les fonctions, variables, journaux et mécanismes déjà fournis
  par le socle commun du projet.
- Ne pas dupliquer une fonction commune sans justification.
- Ne pas modifier le comportement du socle commun depuis un profil.
- Garder les fichiers et paramètres propres au profil dans son dossier,
  sauf convention contraire déjà établie dans le dépôt.
- Un profil ne doit pas désinstaller, reconfigurer ou interrompre les
  services d'un autre profil sans dépendance déclarée et validation.
- Respecter les conventions de nommage, de style et de gestion des erreurs
  déjà utilisées dans le projet.

5. DÉPENDANCES, CONFLITS ET COMPATIBILITÉ
-----------------------------------------
Avant l'installation, identifier et documenter :
- les dépendances obligatoires et facultatives ;
- les profils compatibles et les éventuels conflits ;
- les versions minimales ou contraintes logicielles ;
- les prérequis matériels, système, réseau et stockage ;
- les services existants susceptibles d'entrer en conflit.

Le profil doit contrôler ses prérequis avant de modifier le système.
En cas de conflit ou de prérequis manquant, expliquer le problème et arrêter
proprement plutôt que de poursuivre dans un état incohérent.

6. SERVICES, RÉSEAU ET SÉCURITÉ
-------------------------------
Documenter les ports, protocoles, interfaces d'écoute et flux réseau
nécessaires.

Par défaut :
- ne pas exposer un service sur toutes les interfaces sans nécessité ;
- ne pas ouvrir de port dans le pare-feu sans information et validation ;
- ne pas désactiver le pare-feu ou les protections existantes ;
- utiliser les dépôts officiels et méthodes d'installation documentées ;
- appliquer des permissions minimales et protéger les secrets ;
- ne pas activer une interface d'administration publique par défaut.

Toute action qui modifie sensiblement la sécurité, l'exposition réseau,
le pare-feu, le routage ou les accès doit être expliquée et soumise à
confirmation lorsqu'elle n'a pas été explicitement demandée.

7. DÉPLOIEMENT DES SERVICES AVEC PORTAINER
---------------------------------------------
Portainer doit être la méthode de déploiement et de gestion privilégiée
pour tous les services qui peuvent raisonnablement fonctionner en conteneur.

Règles :
- Privilégier Docker Engine et Docker Compose, avec déploiement des
  applications sous forme de stacks gérées par Portainer.
- Fournir, pour chaque service conteneurisable, les fichiers nécessaires
  à son déploiement (Compose, variables d'environnement d'exemple,
  volumes et réseaux) et documenter leur utilisation dans Portainer.
- Organiser les stacks et leurs ressources de façon claire, avec des noms
  explicites et cohérents avec le profil.
- Persister les données et configurations dans des volumes ou dossiers
  dédiés ; ne pas dépendre du système de fichiers éphémère d'un conteneur.
- Épingler ou encadrer les versions des images lorsque c'est pertinent,
  éviter `latest` en production et documenter la procédure de mise à jour.
- Ne jamais stocker de secrets en clair dans les fichiers versionnés.
- Vérifier l'état des conteneurs, leurs journaux, leurs volumes et leurs
  mécanismes de redémarrage après déploiement.

Si un service ne peut pas être déployé correctement ou de manière fiable
avec Docker/Portainer (par exemple un agent système, un composant noyau,
un service étroitement lié à l'hôte ou une fonction réseau nécessitant
l'accès direct au système), une installation native Debian est autorisée.
Cette exception doit être justifiée dans le README.md du profil et sa
procédure de gestion doit être documentée.

Portainer et Docker constituent un prérequis commun lorsqu'un profil repose
sur des stacks. Le profil doit vérifier leur disponibilité et expliquer
comment les installer ou les rendre disponibles, sans réinstaller ni
remplacer une instance existante sans validation.

8. ACCESSIBILITÉ SUR LE RÉSEAU LOCAL
------------------------------------
Par défaut, les interfaces et services destinés à être utilisés par
l'utilisateur doivent être accessibles depuis le réseau local (LAN).

Pour chaque service, documenter :
- le nom ou l'adresse d'accès (IP/nom DNS local) ;
- le ou les ports publiés et les protocoles utilisés ;
- les éventuelles règles de pare-feu nécessaires ;
- les dépendances éventuelles à un DNS local ou à un reverse proxy.

Règles :
- Publier uniquement les ports nécessaires à l'utilisation du service.
- Configurer l'écoute et les publications Docker pour permettre l'accès
  depuis les machines du LAN, et pas uniquement depuis localhost, lorsque
  l'accès réseau local est attendu.
- Limiter si possible les règles de pare-feu au sous-réseau local concerné ;
  ne pas ouvrir automatiquement l'accès depuis Internet.
- Ne pas exposer les interfaces d'administration ou les services sur
  Internet par défaut.
- Ne pas supposer le sous-réseau LAN : le détecter de manière fiable ou
  demander sa valeur à l'utilisateur si elle est nécessaire.
- Signaler les conflits de ports et proposer une solution documentée.
- Vérifier réellement l'accessibilité depuis le réseau local lorsque
  l'environnement de test le permet.

L'accès LAN ne signifie pas un accès sans authentification : conserver
l'authentification, les contrôles d'accès et les protections propres à
chaque service. Toute exposition hors du LAN doit faire l'objet d'une
demande et d'une validation explicites.

9. OPTIONS ET INTERACTIONS
-------------------------
- Distinguer clairement les composants obligatoires des options facultatives.
- Ne pas installer les options facultatives sans choix explicite de
  l'utilisateur ou valeur par défaut documentée et approuvée.
- Fournir des valeurs par défaut sûres.
- Prévoir un mode non interactif compatible avec l'automatisation lorsque
  l'architecture du projet le permet.
- Ne jamais demander interactivement une information en mode automatisé
  sans mécanisme de valeur ou d'erreur explicite.

8. DOCUMENTATION OBLIGATOIRE
-----------------------------
Chaque profil doit avoir un README.md contenant au minimum :
1. Objectif et cas d'utilisation.
2. Services installés et composants optionnels.
3. Prérequis matériels, Debian, stockage et réseau.
4. Dépendances et conflits avec les autres profils.
5. Ports, protocoles et interfaces d'écoute.
6. Paramètres et choix par défaut.
7. Étapes et commandes d'installation.
8. Étapes de configuration et d'activation.
9. Commandes de vérification et résultats attendus.
10. Dépannage des problèmes courants.
11. Sauvegarde et restauration des données/configurations.
12. Désinstallation ou procédure de retour arrière, si possible.
13. Risques, limites et recommandations de sécurité.

La documentation doit être mise à jour dans le même changement que les scripts
lorsqu'un service, une dépendance, un port, un prérequis ou un comportement
évolue.

9. VÉRIFICATIONS AVANT VALIDATION
---------------------------------
Avant de considérer un profil comme terminé :
- vérifier la syntaxe des scripts (notamment avec bash -n) ;
- vérifier les permissions et chemins utilisés ;
- vérifier la gestion des erreurs et des privilèges ;
- vérifier le comportement en cas de réexécution ;
- vérifier les prérequis, dépendances et conflits ;
- vérifier que check.sh détecte correctement un service absent ou défaillant ;
- vérifier que la documentation correspond exactement au comportement ;
- vérifier qu'aucune donnée ou configuration existante n'est écrasée sans
  avertissement et validation.

Quand un test réel n'est pas possible, le signaler clairement dans la
documentation ou le compte rendu. Ne jamais prétendre qu'un test a réussi
s'il n'a pas été exécuté.

10. AJOUT ET MAINTENANCE D'UN PROFIL
------------------------------------
Pour chaque nouveau profil :
1. Vérifier qu'un profil existant ne couvre pas déjà le même besoin.
2. Définir son périmètre, ses services et ses options.
3. Identifier les dépendances, conflits, ressources et ports.
4. Créer son dossier dans `profiles/`.
5. Créer les scripts nécessaires et le README.md obligatoire.
6. Intégrer le profil au mécanisme de sélection du projet.
7. Ajouter le profil à la liste générale dans `docs/PROFILS_HOMELAB.txt`.
8. Tester les scripts et mettre à jour la documentation.
9. Présenter les limites et les actions qui nécessitent une intervention
   manuelle.

Toute modification ultérieure doit préserver ces règles et mettre à jour
les tests et la documentation concernés.

11. PRINCIPES GÉNÉRAUX
----------------------
- Privilégier la simplicité, la lisibilité et la maintenance.
- Préférer les paquets Debian ou les dépôts officiels des éditeurs.
- Éviter les installations opaques et les scripts distants exécutés
  directement avec les privilèges root.
- Séparer installation, configuration, activation et vérification.
- Prévoir des journaux utiles et des messages d'erreur explicites.
- Favoriser les opérations réversibles et les sauvegardes préalables.
- Ne jamais supposer qu'une VM est vierge : détecter l'existant.
- Documenter toute exception à ces règles et la justifier.
