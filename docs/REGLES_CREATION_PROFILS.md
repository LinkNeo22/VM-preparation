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

4. BASE COMMUNE OBLIGATOIRE : LE PROFIL STANDARDS
----------------------------------------------------
Chaque profil spécialisé doit obligatoirement être construit comme une
extension du profil commun `profiles/standards/`. Il ne constitue pas une
préparation indépendante de Debian : il s'appuie sur le socle Standards
et ajoute uniquement les composants, services et configurations propres
à son usage.

Le profil `standards` est la fondation commune de toutes les VM. Il doit
fournir et configurer les éléments génériques nécessaires. Le profil
spécialisé doit réutiliser cette base au lieu de la recréer, de la remplacer
ou de maintenir une seconde implémentation parallèle.

Ordre d'exécution obligatoire :
1. Détecter l'état de la VM et vérifier les prérequis.
2. Exécuter le profil `standards` afin de préparer le socle commun.
3. Vérifier que le profil `standards` s'est terminé correctement.
4. Exécuter le profil spécialisé sélectionné pour ajouter ses éléments
   spécifiques, en réutilisant les fonctions et composants du socle.
5. Effectuer les vérifications finales du socle et des services spécialisés.

Règles obligatoires :
- Tout profil spécialisé doit déclarer et vérifier sa dépendance au profil
  `standards`.
- Le profil spécialisé doit être conçu en complément du socle : il ajoute
  ses services, paquets, fichiers, configurations et contrôles spécifiques,
  sans refaire la préparation générale déjà assurée par Standards.
- Réutiliser les fonctions, variables, conventions, journaux et mécanismes
  communs existants. Ne pas copier-coller leur implémentation dans les profils.
- Ne pas réinstaller, reconfigurer ou remplacer un composant du socle commun,
  sauf nécessité technique réelle, explicitement justifiée et documentée.
- Garder dans `standards` uniquement ce qui est commun à toutes les VM.
  Les services propres à un usage (multimédia, DNS, supervision, bases de
  données, etc.) appartiennent exclusivement aux profils spécialisés.
- Si le profil `standards` échoue ou si un prérequis commun indispensable
  manque, interrompre le profil spécialisé. Ne pas poursuivre sur une VM
  dans un état incomplet.
- Le moteur principal de sélection/exécution doit garantir automatiquement
  l'exécution préalable de Standards ; l'utilisateur ne doit pas avoir à
  lancer lui-même les deux profils dans le bon ordre.
- Standards ne doit être exécuté qu'une fois par VM et par cycle de
  préparation, même lorsque plusieurs profils spécialisés sont sélectionnés.
- Plusieurs profils spécialisés peuvent ensuite être cumulés ; ils doivent
  respecter leurs dépendances et éviter les doublons ou conflits entre eux.
- Le README de chaque profil doit préciser ce qu'il réutilise de Standards,
  ce qu'il ajoute et les éventuelles exceptions à cette séparation.

5. INTÉGRATION AU SOCLE COMMUN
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

6. DÉPENDANCES, CONFLITS ET COMPATIBILITÉ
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

7. SERVICES, RÉSEAU ET SÉCURITÉ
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

8. DÉPLOIEMENT AUTOMATIQUE ET GESTION AVEC PORTAINER
-------------------------------------------------------
Portainer est la plateforme centrale privilégiée pour déployer et gérer
tous les services qui peuvent raisonnablement fonctionner en conteneur.
L'objectif est que les services soient automatiquement déployés dans
Portainer par les scripts du profil, puis restent administrables depuis
son interface Web.

7.1. Profil dédié à l'infrastructure Portainer
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
- L'installation et la gestion de Portainer Server ainsi que des Agents
  relèvent d'un profil spécialisé dédié à l'infrastructure Portainer.
- Ce profil dédié identifie le rôle de la VM (serveur de gestion ou VM gérée),
  détecte les installations existantes et demande les paramètres nécessaires.
- Sur la VM de gestion, privilégier l'environnement Docker local connecté
  par le socket lorsque cela convient ; un Agent local n'est pas obligatoire.
- Pour les autres VM, choisir Agent classique ou Edge Agent selon la topologie
  réseau, découvrir les Agents classiques déjà actifs sur des réseaux/cibles
  explicitement indiqués, vérifier leur point HTTPS `/ping` et leur empreinte
  TLS, puis proposer leur rattachement à Portainer Server via l'API officielle.
  Le profil ne doit pas installer, mettre à jour, redémarrer ou modifier les
  Agents distants.
- L'ajout d'un Agent doit être confirmé après vérification indépendante de
  son empreinte TLS et de l'identité Docker attendue. Les doublons doivent
  être détectés ; aucune entrée existante ne doit être écrasée ou supprimée.
- Les Agents Edge, qui utilisent un flux sortant différent, doivent rester
  un mécanisme distinct et ne pas être confondus avec les Agents classiques.
- Ne jamais écraser une installation Portainer existante, remplacer ses
  données persistantes ou réinitialiser ses identifiants sans confirmation.
- Préserver les données de Portainer dans un volume persistant et documenter
  sa sauvegarde et sa restauration.
- Les profils applicatifs (Divertissement, etc.) ne gèrent pas le cycle de vie
  de Portainer Server ou des Agents. Ils vérifient seulement que le serveur
  central et l'endpoint de leur VM sont accessibles, puis utilisent l'API
  Portainer pour déployer leurs propres stacks.

7.2. Déploiement automatique des stacks
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
- Les scripts de profils doivent déployer automatiquement les services
  conteneurisables dans l'environnement Portainer cible, sans demander à
  l'utilisateur de recopier manuellement les fichiers Compose dans l'UI.
- Privilégier l'API officielle Portainer pour créer les stacks Compose
  dans l'environnement sélectionné. Une autre méthode automatisable et
  officiellement prise en charge peut être utilisée si elle répond aux
  mêmes exigences.
- Chaque stack doit être créée avec un nom stable, explicite et unique,
  lié au profil et au service.
- Fournir les fichiers Compose et les fichiers de variables d'exemple dans
  le dépôt du profil ; ne jamais versionner de secrets ou mots de passe réels.
- Déployer les stacks de manière idempotente : détecter une stack existante
  et proposer une mise à jour contrôlée plutôt que créer des doublons.
- Ne jamais supprimer une stack, ses volumes ou ses données lors d'une
  mise à jour ordinaire sans demande et confirmation explicites.
- Vérifier après déploiement que la stack apparaît dans Portainer et que
  ses conteneurs sont démarrés et fonctionnels.

7.3. Modification depuis l'interface Portainer
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
- Toute stack déployée automatiquement doit rester visible et gérable dans
  l'interface Portainer.
- Lorsque la fonctionnalité est prise en charge par la méthode de
  déploiement retenue, l'utilisateur doit pouvoir consulter et modifier
  le contenu Compose, les variables et les paramètres de la stack depuis
  Portainer, puis appliquer/redéployer les changements.
- Pour satisfaire cette exigence, privilégier les stacks gérées par
  Portainer avec contenu Compose enregistré dans Portainer (déploiement
  via l'éditeur Web/API). Les stacks pilotées par Git peuvent être utilisées
  si elles sont nécessaires, mais leur mode de modification et de
  synchronisation doit être clairement expliqué ; ne pas promettre une
  édition directe qui serait bloquée par leur mode de gestion.
- Documenter les éventuelles limites d'édition selon le type de stack,
  l'édition de Portainer et la méthode de déploiement.
- Éviter qu'une réexécution du script écrase silencieusement les modifications
  manuelles effectuées dans Portainer. Avant une mise à jour, détecter ou
  signaler les écarts et demander le comportement à appliquer.

7.4. API, authentification et secrets
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
- Utiliser l'API officielle Portainer et un compte disposant uniquement des
  droits nécessaires à l'environnement et aux stacks concernés.
- Demander ou générer les jetons d'accès de façon sécurisée ; ne jamais les
  inscrire en dur dans les scripts, les fichiers Compose ou le dépôt Git.
- Stocker les secrets localement avec des permissions restrictives, ou les
  demander au moment de l'exécution selon le mode interactif/non interactif.
- Ne jamais afficher les mots de passe, jetons ou clés dans les journaux.
- Gérer les erreurs API, délais d'attente, certificats TLS et réponses
  d'authentification ; arrêter proprement si l'API n'est pas disponible.
- Ne pas désactiver la vérification TLS pour contourner un problème de
  certificat, sauf exception explicitement documentée et validée.

7.5. Exceptions à Portainer
~~~~~~~~~~~~~~~~~~~~~~~~~~~
Si un service ne peut pas être déployé correctement ou de manière fiable
avec Docker/Portainer (agent système, composant noyau, service étroitement
lié à l'hôte ou fonction nécessitant un accès direct au système), une
installation native Debian est autorisée. Cette exception doit être
justifiée dans le README.md du profil et sa procédure de gestion documentée.

Docker et Portainer constituent un prérequis pour tout profil qui déploie
des stacks. Le profil doit vérifier leur disponibilité et expliquer leur
installation ou leur rattachement sans réinstaller ni remplacer une
instance existante sans validation.

9. ACCESSIBILITÉ SUR LE RÉSEAU LOCAL
------------------------------------
Par défaut, les interfaces et services destinés à être utilisés par
l'utilisateur doivent être accessibles depuis le réseau local (LAN).

9.1. ADRESSES IP ET NOMS DE DOMAINE
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
Aucun script, fichier Compose, fichier de configuration ou modèle généré
ne doit imposer ni coder en dur une adresse IP ou un nom de domaine
correspondant à l'environnement de l'utilisateur.

Règles obligatoires :
- Ne jamais inventer, supposer ou réutiliser arbitrairement une adresse IP,
  un nom de domaine ou un nom DNS propre à l'installation.
- Lorsqu'une adresse IP, un nom de domaine, un nom DNS ou une autre
  information d'adressage est nécessaire, demander sa valeur à la personne
  qui exécute le script.
- La saisie doit pouvoir être laissée vide lorsque le paramètre est
  facultatif. Dans ce cas, conserver une configuration neutre et ne pas
  fabriquer de valeur de remplacement.
- Si l'information est indispensable au fonctionnement d'une fonctionnalité,
  expliquer pourquoi et demander explicitement sa valeur. L'utilisateur
  doit pouvoir annuler cette fonctionnalité ou l'installation concernée
  plutôt que de fournir une valeur inventée.
- En mode non interactif, accepter ces paramètres par arguments, variables
  d'environnement ou fichier de configuration prévu à cet effet. Si une
  valeur obligatoire manque, arrêter proprement avec un message explicite ;
  ne jamais la deviner.
- Les exemples de documentation et les valeurs par défaut ne doivent pas
  être présentés comme des paramètres réels de l'installation.
- Ne pas remplacer une adresse ou un domaine déjà configuré sans avertir
  l'utilisateur et obtenir sa validation.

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


10. SÉLECTION DU STOCKAGE ET DES DOSSIERS DE DONNÉES
----------------------------------------------------
Lors de l'installation et de la configuration d'un service qui utilise des
fichiers ou des données personnelles, l'utilisateur doit pouvoir choisir
où se trouvent les données que ce service doit lire ou écrire.

Cela concerne notamment les bibliothèques multimédias de Jellyfin, les
livres de Kavita, les documents, les photos, les sauvegardes et tout autre
contenu géré par un service.

Règles obligatoires :
- Demander à l'utilisateur le ou les chemins de stockage à utiliser lorsque
  le service en a besoin. Permettre de choisir des dossiers différents pour
  les différentes bibliothèques ou catégories de données.
- Autoriser une réponse vide pour tout chemin facultatif. Ne pas inventer
  de chemin ni imposer un emplacement personnel par défaut.
- Expliquer clairement le rôle de chaque chemin demandé : données à lire,
  données à écrire, configuration, cache ou stockage persistant du service.
- Pour les services Docker/Portainer, distinguer explicitement le chemin
  réel sur l'hôte (source du montage) du chemin utilisé à l'intérieur du
  conteneur (destination du montage). Afficher cette correspondance à
  l'utilisateur et la documenter.
- Vérifier que les chemins renseignés existent et sont accessibles. Si un
  dossier doit être créé, demander confirmation avant sa création et ne
  jamais remplacer ou déplacer des données existantes.
- Vérifier et expliquer les droits nécessaires pour l'utilisateur ou le
  groupe exécutant le service. Ne pas appliquer de permissions trop larges
  (par exemple chmod 777) pour contourner un problème d'accès.
- Permettre de choisir un accès en lecture seule lorsque le service doit
  uniquement consulter les fichiers ; n'accorder l'écriture que si elle
  est réellement nécessaire et acceptée par l'utilisateur.
- Ne jamais formater, partitionner, monter ou modifier automatiquement un
  disque ou un système de fichiers dans le seul but de configurer un service.
  Toute opération de ce type nécessite une demande et une confirmation
  explicites, avec avertissement sur les risques de perte de données.
- En mode non interactif, accepter les chemins via les paramètres prévus
  (arguments, variables d'environnement ou fichier de configuration).
  Si un chemin indispensable manque, arrêter proprement ou désactiver la
  fonctionnalité concernée ; ne jamais deviner un emplacement.
- Conserver les choix de stockage dans une configuration identifiable et
  persistante afin qu'une réexécution ne perde pas les paramètres choisis.
- Ne jamais écraser, déplacer ou supprimer les données de l'utilisateur
  lors d'une installation, d'une mise à jour ou d'une réexécution.
- Documenter les chemins configurés, les montages, les droits requis et
  la procédure permettant de modifier ultérieurement ces emplacements.

Le README de chaque profil doit donner des exemples concrets de sélection
des dossiers propres à ses services, sans présenter les chemins d'exemple
comme des valeurs imposées.

11. OPTIONS ET INTERACTIONS
-------------------------
- Distinguer clairement les composants obligatoires des options facultatives.
- Ne pas installer les options facultatives sans choix explicite de
  l'utilisateur ou valeur par défaut documentée et approuvée.
- Fournir des valeurs par défaut sûres.
- Prévoir un mode non interactif compatible avec l'automatisation lorsque
  l'architecture du projet le permet.
- Ne jamais demander interactivement une information en mode automatisé
  sans mécanisme de valeur ou d'erreur explicite.

12. DOCUMENTATION OBLIGATOIRE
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

12.1. SYNCHRONISATION OBLIGATOIRE DE LA DOCUMENTATION
--------------------------------------------------------
Toute modification du projet qui change, ajoute, retire ou corrige un
comportement doit entraîner la vérification et, si nécessaire, la mise à
jour de toutes les documentations concernées dans le même changement de
code. Cette règle s'applique à tous les profils, au socle Standards, au
moteur commun, aux scripts, aux services, aux fichiers Compose, aux
configurations, aux outils d'inventaire et aux mécanismes de déploiement.

La documentation fait partie intégrante de la modification : une évolution
ne peut pas être considérée comme terminée si les textes concernés sont
devenus inexacts, contradictoires ou incomplets.

12.1.1. Documents à examiner
~~~~~~~~~~~~~~~~~~~~~~~~~~~~
Selon la portée du changement, examiner systématiquement :
- le README.md du dépôt (présentation, installation et parcours général) ;
- les documents de référence dans `docs/` (règles, architecture, profils,
  déploiement, inventaire et procédures) ;
- `profiles/README.md` et le README du profil concerné ;
- les README des composants communs et des sous-systèmes concernés ;
- les exemples de commandes, fichiers de configuration, modèles .env,
  Compose et procédures de dépannage ;
- les documentations des autres profils qui dépendent du composant modifié
  ou dont le fonctionnement peut être affecté.

Il ne suffit pas de modifier uniquement le README du profil directement
concerné si le changement affecte aussi le socle, le moteur commun, les
autres profils ou le fonctionnement global du projet.

12.1.2. Exactitude et cohérence
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
- Décrire le comportement réellement implémenté et vérifié, pas le
  comportement souhaité, envisagé ou prévu dans une évolution future.
- Distinguer explicitement les fonctionnalités disponibles, facultatives,
  expérimentales, limitées, non testées et prévues pour plus tard.
- Ne pas présenter une intégration, une automatisation, une découverte,
  une vérification ou une compatibilité comme opérationnelle si le code ne
  la réalise pas réellement.
- Synchroniser les options CLI, paramètres, variables d'environnement,
  valeurs par défaut, noms de services, ports, protocoles, chemins,
  permissions, dépendances, prérequis, sorties et codes de retour avec
  l'implémentation.
- Vérifier que les exemples de commandes et de configuration sont valides
  et correspondent aux options réellement acceptées.
- Mettre à jour les liens, renvois, arborescences, tableaux récapitulatifs
  et listes de services lorsqu'un fichier, un profil ou un service évolue.
- Supprimer ou corriger les informations obsolètes et les contradictions ;
  ne pas simplement ajouter une nouvelle explication à côté d'une ancienne.
- Lorsque le comportement est volontairement limité ou manuel, expliquer
  précisément ce que le script fait, ce qu'il ne fait pas et les étapes
  restant à la charge de l'administrateur.

12.1.3. Vérification avant validation
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
Avant de terminer une modification :
1. Identifier les fichiers et comportements modifiés.
2. Rechercher toutes les documentations qui mentionnent ces composants,
   options, services, ports, chemins ou procédures.
3. Comparer les descriptions au code, aux tests et aux fichiers Compose
   réellement concernés.
4. Mettre à jour les documents concernés dans la même branche et le même
   changement que l'implémentation.
5. Vérifier les exemples de commandes et de configuration lorsque cela
   est possible.
6. Contrôler les liens internes, ancres, chemins de fichiers et renvois.
7. Relire les documents liés pour détecter les contradictions introduites
   par la modification.
8. Signaler explicitement les vérifications impossibles et les points qui
   restent à confirmer.

Une modification documentaire seule est également soumise à cette règle :
elle doit être confrontée à l'implémentation avant d'être validée.

12.1.4. Critère de validation
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
Une modification ne doit pas être déclarée terminée ou prête à fusionner
si une documentation affectée décrit encore l'ancien comportement, affirme
une fonctionnalité inexistante ou contredit le code. Si aucune mise à jour
n'est nécessaire, cette absence de changement documentaire doit être
justifiée dans le compte rendu de la modification.

La pull request ou le compte rendu doit préciser les documentations
examinées et mises à jour, ainsi que les contrôles effectués. La mise à jour
de la documentation et celle du code doivent être livrées ensemble, sauf
contrainte technique explicitement expliquée.

13. VÉRIFICATIONS AVANT VALIDATION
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

14. AJOUT ET MAINTENANCE D'UN PROFIL
------------------------------------
Pour chaque nouveau profil :
1. Vérifier qu'un profil existant ne couvre pas déjà le même besoin.
2. Définir son périmètre, ses services et ses options.
3. Identifier les dépendances, conflits, ressources et ports.
4. Créer son dossier dans `profiles/`.
5. Créer les scripts nécessaires et le README.md obligatoire.
6. Intégrer le profil au mécanisme de sélection du projet.
7. Ajouter le profil à la liste générale dans `docs/PROFILS_HOMELAB.txt`.
8. Tester les scripts du profil : contrôle syntaxique (notamment `bash -n`),
   tests automatisés disponibles et vérifications fonctionnelles adaptées.
   Si un test ne peut pas être exécuté, le signaler explicitement sans le
   présenter comme réussi.
9. Mettre à jour dans le même changement toutes les documentations affectées,
   puis vérifier leur exactitude par rapport au code, aux tests et aux fichiers
   Compose.
10. Contrôler les liens internes, exemples, commandes et renvois des documents
    concernés.
11. Présenter les limites et les actions qui nécessitent une intervention
    manuelle.

Toute modification ultérieure doit préserver ces règles et mettre à jour
les tests et la documentation concernés.

15. PRINCIPES GÉNÉRAUX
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

16. CONTRAT OBLIGATOIRE DE DÉPLOIEMENT PORTAINER POUR TOUS LES PROFILS
----------------------------------------------------------------------------

Tout nouveau profil, ainsi que toute évolution d'un profil existant qui
déploie des applications Docker/Compose, doit obligatoirement suivre
l'architecture commune de préparation locale et d'importation différée.
Cette règle est un contrat d'architecture : aucun profil ne doit inventer
son propre système de génération, d'export ou d'import Portainer.

16.1. Réutiliser le moteur commun
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
- Utiliser les outils fournis dans `profiles/common/` : `deployment.py`,
  `verify-target.py`, `portainer-import.py` et le client API commun.
- Ne pas recopier ces outils dans le dossier du profil et ne pas réécrire
  dans le profil le format du manifeste, l'export d'archive, la vérification
  de cible ou les appels API Portainer.
- Le profil reste responsable de ses applications : choix des services,
  collecte des paramètres, génération de leurs Compose et variables,
  validation métier, documentation et vérifications propres aux applications.
- Le moteur commun reste responsable des opérations transversales :
  manifeste, identité de la VM et du moteur Docker, empreintes des fichiers,
  protection des secrets, archive de transfert, vérification de cible et
  import dans Portainer.
- Si le moteur commun ne prend pas encore en charge un besoin d'un nouveau
  profil (type de déploiement, métadonnée, variable ou service), faire évoluer
  `profiles/common/` de manière générique et rétrocompatible, avec ses tests
  et sa documentation. Ne pas contourner cette limite avec un importateur
  spécifique au profil.
- Toute nouvelle application doit être ajoutée explicitement au mécanisme
  commun de validation/enregistrement des applications si celui-ci utilise
  une liste autorisée. Ajouter les tests correspondants. Ne jamais supposer
  qu'un service non enregistré sera accepté automatiquement.

16.2. Cycle obligatoire en trois modes
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
Chaque profil applicatif doit proposer et documenter les modes suivants,
lorsqu'il contient des services Docker/Compose :

1. `prepare` (mode par défaut) : prépare la VM, exécute/préserve le socle
   Standards, vérifie les prérequis et les stockages, génère les fichiers
   Compose et variables de chaque application, puis appelle le moteur commun
   pour produire un dossier de déploiement avec manifeste. Ce mode ne doit
   pas nécessiter Portainer Server, ne doit pas appeler son API et ne doit
   jamais exécuter `docker compose up` ni démarrer les applications.
2. `direct` : option explicite permettant de déployer immédiatement les
   stacks préparées vers le Portainer Server central, au moyen du mécanisme
   commun/API officielle. Vérifier l'endpoint et l'identité de la VM avant
   toute création. Ce mode ne doit pas constituer une implémentation parallèle.
3. Import différé : après préparation et vérification sur la VM cible,
   exporter l'archive expurgée, la transférer vers une machine d'administration
   et utiliser `profiles/common/portainer-import.py` pour importer les stacks.
   L'import ne doit pas dépendre de l'exécution du profil applicatif sur la
   machine d'administration.

Si un profil ne peut pas offrir l'un de ces modes pour une raison technique,
il doit documenter précisément la limitation et obtenir une évolution du
moteur commun plutôt que modifier silencieusement le contrat.

16.3. Format et contenu du déploiement
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
- Générer un Compose autonome par application/service déployable. Une
  application = une stack Portainer indépendante, sauf justification
  technique documentée et validée.
- Utiliser des noms de stacks stables, uniques et prévisibles, préfixés ou
  autrement rattachés au profil. Ne pas utiliser de nom aléatoire à chaque
  exécution.
- Produire les fichiers attendus par le moteur commun : Compose, variables
  d'environnement et exemples expurgés, ainsi qu'un manifeste versionné.
  Respecter exactement le schéma et les conventions définis dans
  `profiles/common/README.md` et le code commun.
- Le manifeste doit permettre d'identifier au minimum le profil, la cible
  (identité de VM et Docker), les applications/stacks, les fichiers et leurs
  empreintes, les variables nécessaires et les chemins de stockage hôte.
- Les chemins inscrits dans les montages Compose sont ceux de la VM cible.
  Ils ne doivent jamais être remplacés par des chemins de la machine
  d'administration. Les destinations dans les conteneurs doivent être
  distinctes et documentées.
- Conserver les choix de configuration et de stockage de manière persistante
  pour permettre une nouvelle préparation sans perdre les paramètres.
- Vérifier les fichiers Compose et toutes les variables référencées avant
  de produire le manifeste. Arrêter proprement si une valeur obligatoire
  manque ou si un fichier est invalide.

16.4. Secrets, transfert et intégrité
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
- Ne jamais versionner de secrets réels, jetons Portainer, mots de passe ou
  clés privées.
- Protéger les fichiers locaux contenant des secrets par des permissions
  restrictives (au minimum équivalentes à 0600 pour les fichiers sensibles).
- Ne jamais inclure les secrets en clair dans le manifeste, les journaux,
  les exemples ou l'archive transférée. Les demander de nouveau de manière
  sécurisée au moment de l'import si nécessaire.
- Ne jamais enregistrer le jeton API Portainer dans le dossier de déploiement,
  le manifeste, l'archive ou l'historique.
- Vérifier les empreintes des Compose et du manifeste à l'import. Refuser
  l'import si les fichiers ont été modifiés depuis la préparation, sauf
  procédure explicite de nouvelle préparation.
- Transférer l'archive par un canal de confiance. Une preuve de vérification
  opérationnelle n'est pas nécessairement une signature cryptographique ;
  ne jamais la présenter comme telle.

16.5. Vérification de la cible et comportement de l'import
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
- Exécuter `verify-target.py` sur la VM qui héberge réellement Docker, avant
  l'export. Vérifier localement les chemins hôte, leur existence/accessibilité,
  les ports et l'identité de la machine lorsque ces contrôles sont applicables.
- Ne pas prétendre que l'API Portainer ou Docker Agent peut vérifier
  arbitrairement l'arborescence ou les permissions de l'hôte distant.
- L'importateur commun doit utiliser l'API officielle Portainer avec TLS
  vérifié, sélectionner explicitement l'endpoint et comparer son identité
  Docker à celle du manifeste.
- Refuser les endpoints non pris en charge, les cibles non correspondantes,
  les stacks déjà existantes ou tout conflit non résolu. Ne jamais mettre à
  jour, écraser ou supprimer silencieusement une stack existante.
- Après création, contrôler l'état des stacks/containers et enregistrer un
  historique sans y écrire de secrets.
- Les profils ne doivent pas appeler directement l'API Portainer pour
  contourner ces contrôles, ni créer un deuxième client API local.

16.6. Tests et documentation obligatoires
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
Pour chaque nouveau profil ou application ajoutée :
- Ajouter des tests qui vérifient la génération des Compose, la séparation
  des stacks, les variables requises, les chemins de stockage et l'absence
  de secrets dans l'export.
- Tester le mode `prepare` en s'assurant qu'aucun déploiement ou démarrage
  applicatif n'est déclenché et qu'aucun accès à Portainer Server n'est requis.
- Ajouter ou adapter des tests du moteur commun pour les nouveaux formats,
  métadonnées ou types d'applications.
- Tester les refus d'import en cas de cible incorrecte, de stack existante,
  de fichier modifié ou de preuve absente, selon les cas concernés.
- Documenter les commandes réelles du profil pour préparer, vérifier,
  exporter, transférer et importer ; distinguer clairement les actions
  exécutées sur la VM cible de celles exécutées sur la machine d'administration.
- Documenter les ports, chemins hôte/conteneur, variables, secrets à fournir,
  limites de vérification et opérations nécessitant une confirmation.
- Ne déclarer un import réel validé que s'il a été exécuté contre un
  Portainer Server de test. Les tests simulés et les tests unitaires doivent
  être identifiés comme tels.

16.7. Référence d'implémentation
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
Avant de développer un profil, lire et respecter :
- `profiles/common/README.md` : procédure et commandes communes ;
- `docs/PORTAINER_IMPORT_DIFFERE.md` : architecture et flux d'import ;
- le code et les tests de `profiles/common/` : contrat technique effectif.

En cas de divergence entre un exemple de profil et le moteur commun, le
contrat du moteur commun et cette règle prévalent. Toute évolution du
contrat doit être faite dans `profiles/common/`, testée, documentée et
prise en compte par les profils déjà existants.

17. PROFIL ADMINISTRATION
-------------------------

Le profil `profiles/administration/` est le plan de contrôle central de
l'infrastructure. Il reste un profil spécialisé et doit donc exécuter
Standards avant toute opération spécifique.

Périmètre :
- Portainer CE Server : service central, initialisé localement lors du
  premier démarrage car il ne peut pas être importé dans sa propre instance.
  Cette exception doit être explicite (`--bootstrap-portainer`) et limitée
  à Portainer Server.
- Portainer Agent : installé sur chaque VM distante à administrer ; il ne
  doit pas être lancé par défaut sur la VM centrale. Son bootstrap local est
  une exception explicite au moteur d'import, car il constitue le canal
  d'administration nécessaire au déploiement des autres stacks sur cet hôte.
  Le script dédié doit préparer par défaut et ne démarrer l'Agent qu'avec une
  option explicite ; les contrôles de cible et de sécurité restent
  obligatoires. L'ajout de l'environnement dans Portainer Server est
  documenté et confirmé par l'administrateur. Edge Agent reste une variante
  distincte.
- Uptime Kuma : supervision de disponibilité, facultative.
- Beszel Hub : supervision des ressources, facultative et nécessitant des
  agents sur les hôtes suivis.
- Dozzle : consultation des journaux Docker locaux, facultative et réservée
  aux administrateurs de confiance.
- NetBox Community : inventaire DCIM/IPAM facultatif, avec PostgreSQL et Valkey ;
  ses répertoires médias, rapports et scripts doivent être accessibles en
  écriture au groupe utilisé par le conteneur NetBox.

Les services applicatifs provenant d'autres profils ne doivent pas être
dupliqués sur la VM Administration sans besoin fonctionnel documenté. Le
profil centralise leur gestion dans Portainer ; il n'installe pas Jellyfin,
Immich, Kavita ou les autres applications Divertissement.

Les services facultatifs du profil Administration doivent être sélectionnés
explicitement (seul Portainer est sélectionné par défaut), préparés comme des
stacks Compose autonomes et importés via le moteur commun. Le profil propose
le mode `prepare` par défaut et le mode `direct` explicite, qui appelle
l’importateur commun après préparation ; le bootstrap initial de Portainer
reste une étape séparée.
Portainer Server lui-même est l'unique exception de bootstrap local. Ne
jamais tenter de créer une stack Portainer Server dans l'instance Portainer
qu'elle héberge.

Le profil Administration est également le point d'arrivée prévu pour le
transfert temporaire des archives préparées par les profils applicatifs.
Tant que le récepteur sécurisé (jeton aléatoire à usage unique, expiration,
validation stricte de l'archive et arrêt automatique) n'est pas implémenté
et testé, aucun port de réception ne doit être ouvert et le transfert doit
rester manuel par un canal de confiance.

Les services d'administration ne doivent être publiés que sur l'adresse
LAN fournie à l'exécution. Aucun nom de domaine ni aucune adresse IP ne
doivent être codés en dur. Le profil ne modifie pas le pare-feu et ne doit
pas exposer les interfaces d'administration sur Internet.


18. INVENTAIRE DES VM ET COMPATIBILITÉ HYPERVISEUR
----------------------------------------------

Le profil Administration est le plan de contrôle du parc de VM et des
profils. Il ne doit pas devenir un regroupement des applications métiers
des profils spécialisés.

L'inventaire doit être indépendant de l'hyperviseur. Proxmox VE est un
adaptateur facultatif, pas une dépendance obligatoire. Le modèle doit
permettre de référencer des VM sous VMware, Hyper-V, libvirt/KVM,
VirtualBox, cloud, autre environnement ou sans hyperviseur identifié.

Chaque entrée peut contenir un identifiant stable, un nom, un rôle,
l'hyperviseur et son nœud éventuel, l'identifiant de VM, une adresse
facultative, le système, un état, les profils installés, des tags et des
notes. Les champs hyperviseur, identifiant externe et réseau sont
facultatifs. L'inventaire ne stocke aucun secret.

L'inventaire initial peut être alimenté manuellement et ne doit pas
nécessiter d'API hyperviseur. Les adaptateurs automatiques sont séparés,
optionnels et utilisent des API officielles avec des droits minimaux.
L'absence d'adaptateur ne doit pas empêcher la gestion des conteneurs
d'une VM via Portainer.

Les connecteurs actuellement fournis dans le profil Administration sont
facultatifs et en lecture seule :
- Proxmox VE : API HTTPS avec jeton à droits minimaux, VM QEMU et LXC ;
- VMware vCenter : API REST vSphere avec compte à rôle de lecture seule ;
  les hôtes ESXi autonomes ne sont pas couverts ;
- Microsoft Hyper-V : export local via PowerShell sur l'hôte Windows, puis
  import contrôlé du JSON dans l'inventaire Administration. Aucun accès
  WinRM distant n'est configuré.

La découverte ne doit jamais démarrer, arrêter, créer, modifier, migrer ou
supprimer une VM. L'import dans l'inventaire est simulé par défaut et exige
une option d'application explicite. Les champs saisis manuellement (adresse,
rôle, profils, tags, notes) doivent être préservés ; une VM absente d'une
source ne doit jamais être supprimée ou déclarée hors ligne implicitement.
Les connexions API doivent vérifier TLS et ne jamais enregistrer les secrets.

Distinguer obligatoirement l'état de la VM, l'état de l'agent de
gestion/supervision, l'état de l'environnement Docker et des stacks, et
l'état des applications.

Portainer gère les conteneurs et stacks, pas le cycle de vie des VM.
Les opérations hyperviseur (démarrage, arrêt, snapshot, suppression,
allocation de ressources) doivent passer par un adaptateur explicite,
avec affichage de la cible et confirmation pour toute action sensible.
Aucune opération destructive ne doit être exécutée implicitement.

L'outil d'inventaire doit protéger les fichiers (répertoire 0700,
fichier 0600), écrire atomiquement, valider le schéma et ne jamais
enregistrer de mots de passe, jetons, clés privées ou secrets.


18. NETBOX ET CATALOGUES PORTAINER EXTERNES
-------------------------------------------

NetBox Community peut être proposé comme service facultatif du profil
Administration pour l'inventaire DCIM/IPAM. Sa stack doit être autonome,
inclure ses dépendances nécessaires (PostgreSQL et Valkey), conserver ses
données dans des volumes persistants configurables et utiliser des secrets
générés localement. Les secrets ne doivent jamais être exportés en clair
dans les archives de déploiement.

NetBox est un référentiel d'inventaire, pas un outil de découverte ou de
supervision en temps réel. Les synchronisations avec les hyperviseurs et
les autres sources ne doivent être activées que par des adaptateurs
explicites, facultatifs, documentés et utilisant des droits minimaux.

Le projet ne doit pas créer ni maintenir un catalogue officiel
VM-preparation d'applications Docker. Portainer conserve ses App Templates
natifs et l'utilisateur peut configurer lui-même des catalogues tiers
compatibles. Les catalogues communautaires restent externes, non garantis
par le projet et chaque modèle doit être vérifié avant déploiement.
