# ✨ Magic Babysitt — récapitulatif de l'application

> **Message pour Claude**
> Voici la description complète d'une petite application web que j'ai fait développer pour organiser la garde d'enfants entre des familles et des baby-sitters (« nounous ») de mon quartier. Lis-la en entier, puis propose-moi des améliorations : fonctionnalités utiles qui manquent, frictions dans le parcours des familles et des nounous, risques (sécurité, vie privée, juridique, fiabilité), idées pour faire grandir l'usage et pistes de revenus. Classe tes propositions par impact et par effort, et pose-moi les questions qui t'aideraient à mieux prioriser.

---

## 1. Le contexte et l'objectif

- **Problème** : les familles cherchent régulièrement quelqu'un pour garder leurs enfants en fin de journée ou en soirée. Les nounous ont des disponibilités variables. L'organisation se fait aujourd'hui par messages, au cas par cas, avec des oublis et des annulations de dernière minute.
- **Solution** : un calendrier partagé. Chaque famille indique ses **besoins**, chaque nounou ses **disponibilités** ; l'appli montre automatiquement qui correspond à qui. La garde est **confirmée** quand les deux côtés l'ont validée, et toute annulation déclenche une alerte spécifique.
- **Échelle actuelle** : petit cercle de confiance, au départ 10 familles et 10 nounous (extensible), dans un quartier de Marseille.
- **Usage** : surtout sur téléphone, en français.

## 2. Les utilisateurs et leurs accès

| Rôle | Ce qu'il voit | Ce qu'il fait |
|---|---|---|
| **Famille** | Son calendrier de besoins + les disponibilités de **toutes les nounous**. Ne voit pas les autres familles. | Saisit ses besoins, valide une nounou, annule, consulte son récap. |
| **Nounou** | Son calendrier de disponibilités + les besoins de **toutes les familles**. Ne voit pas les autres nounous. | Saisit ses dispos, valide une famille, annule, consulte son récap. |
| **Admin** | La liste de tous les codes. | Nomme les familles et nounous, change leurs photos, régénère les codes, en ajoute, active ou désactive des comptes, gère l'encart publicitaire, voit l'auteur des idées. |

- **Connexion** : pas de compte ni de mot de passe. Chaque personne reçoit un **code d'accès personnel** de 10 caractères, choisi au hasard. On le saisit une fois, et le téléphone le mémorise.
- Les codes non renommés (« Famille 3 », « Nounou 7 ») sont classés après les autres ; les listes sont triées de A à Z.

## 3. Les fonctionnalités

### 3.1 Calendrier (onglet « Calendrier »)
- **Vue mensuelle**, avec glissement à gauche ou à droite (ou flèches) pour changer de mois.
- **Types de créneaux** :
  - Sortie d'école : 17h30–19h30 ;
  - Soirée : 19h30–23h30 ;
  - Soirée complète : 17h30–23h30 ;
  - **Créneau spécial** : heures libres, la fin peut passer minuit, 16 h maximum.
- **Côté famille, pour chaque créneau** :
  - nombre d'enfants (1 à 10) ;
  - tarif horaire proposé (€/h) ;
  - repas de la nounou inclus (oui ou non) ;
  - téléphone et adresse de la garde.

  Les dernières valeurs saisies sont pré-remplies la fois suivante.
- **Barre de vignettes** (photo ou initiales) des nounous, ou des familles côté nounou. Toucher une vignette filtre le calendrier sur cette personne.
- **Code couleur des cases** :
  - vert : il y a une correspondance (« ✓ 3 » = 3 personnes compatibles) ;
  - vert plein + 🔒 : garde confirmée, avec la vignette du partenaire ;
  - orange : à valider ou en attente ;
  - pointillés : correspondance partielle.
- **Panneau du jour** :
  - saisie de son créneau ;
  - liste des partenaires présents ce jour-là, chacun avec un statut (« ça matche », « à toi de valider », « en attente », « déjà pris », « partiel », « créneaux différents ») et le bouton d'action correspondant.
- **Créneaux récurrents** : par exemple « tous les mardis et jeudis, sortie d'école, du … au … » (un an maximum). Les jours déjà validés ne sont pas touchés.
- **Jours passés** : modifiables pendant 7 jours, par exemple pour enregistrer après coup une garde qui a eu lieu. Au-delà, ils sont verrouillés.
- **Récap du mois affiché**, sous le calendrier : nombre de gardes confirmées, heures et montant (heures × tarif), par partenaire et au total, avec les jours concernés.

### 3.2 Règles de correspondance et de validation
- Une dispo de nounou **couvre** un besoin si ses heures l'englobent entièrement (par exemple une dispo 17h–22h couvre un besoin 18h–21h30). Un chevauchement sans inclusion compte comme une correspondance **partielle**, qu'on ne peut pas valider.
- **Validation en deux temps** : l'un valide, l'autre est notifié, puis valide à son tour. La garde est alors **confirmée** et les deux sont notifiés.
- **Une famille peut valider plusieurs nounous** pour le même besoin. La première qui confirme obtient la garde ; les autres propositions tombent automatiquement, avec une notification.
- **Une nounou peut avoir plusieurs gardes le même jour**, si elles ne se chevauchent pas. À la confirmation, ses autres propositions qui chevauchent tombent.
- **Après validation**, on ne peut plus modifier les conditions du créneau (horaires, enfants, tarif, repas) sans retirer d'abord sa validation. Le téléphone et l'adresse restent modifiables.
- **Modifier son créneau** alors que l'autre avait validé retire sa validation, et il en est prévenu.
- **Annuler une garde confirmée** envoie une **alerte d'annulation spécifique** : bandeau rouge à acquitter (« J'ai vu »), notification persistante, vibration.

### 3.3 Coordonnées et vie privée
- Le téléphone et l'adresse de la famille ne sont transmis à la nounou **que pour une garde confirmée, et seulement à partir du jour même**. Avant, elle voit « visibles le jour de la garde ». Le serveur applique la règle, pas seulement l'affichage.
- Le jour J, le numéro s'appelle d'un toucher, et l'adresse ouvre Google Maps.
- Les familles ne voient jamais les autres familles ; les nounous ne voient jamais les autres nounous.
- Quand un partenaire est déjà pris avec quelqu'un d'autre, on voit seulement qu'il est pris, pas avec qui.

### 3.4 Onglet « À venir »
- Liste chronologique, regroupée par mois :
  - gardes confirmées ;
  - gardes à valider (avec un badge sur l'onglet) ;
  - gardes en attente de l'autre ;
  - créneaux encore sans garde.
- Chaque carte affiche les conditions (enfants, tarif, repas) et les coordonnées quand elles sont disponibles. Toucher une carte ouvre le jour correspondant.

### 3.5 Onglet « Idées » (boîte à idées)
- Chacun peut proposer une idée en **200 caractères maximum**, dans la limite de 5 par heure.
- On vote « **+** » sur les idées des autres (pas sur les siennes), et on peut retirer son vote. Les idées sont triées par votes.
- **Anonyme** : l'auteur s'affiche « Une famille » ou « Une nounou ». Seul l'admin voit le nom.
- On peut supprimer ses propres idées ; l'admin peut supprimer toutes les idées.

### 3.6 Notifications
- **Dans l'appli** :
  - popups à l'arrivée d'un événement ;
  - liste complète des notifications ;
  - badge sur la cloche ;
  - mise à jour automatique toutes les 10 s (en pause pendant une saisie).
- **Notifications push** (téléphone, même appli fermée) :
  - activables par appareil, avec un bouton « Envoyer un test » ;
  - sur iPhone, seulement une fois l'appli ajoutée à l'écran d'accueil.
- **Événements notifiés** :
  - validation reçue (à toi de verrouiller) ;
  - garde confirmée ;
  - validation retirée ;
  - créneau modifié par l'autre ;
  - garde annulée (alerte renforcée) ;
  - partenaire devenu indisponible ;
  - compte désactivé (les gardes à venir sont annulées).

### 3.7 Profil et vignettes
- Chacun peut ajouter ou changer sa photo de profil, redimensionnée automatiquement à 160 px. Le nom est fixé par l'admin.

### 3.8 Administration
- **Codes** : liste des familles et des nounous, avec pour chacune :
  - nom modifiable ;
  - photo ;
  - code (copiable d'un toucher) ;
  - « générer un nouveau code » ;
  - « actif / inactif ».
- **Ajout** : de nouvelles familles ou nounous, avec un code généré au hasard.
- **Désactivation d'un compte** : la personne ne peut plus se connecter, disparaît des listes, et ses gardes à venir sont annulées avec notification.
- **Encart publicitaire** : image (redimensionnée à 900 px de large) et lien, affichés en haut de l'appli pour tout le monde, avec la mention « Annonce ». S'il n'y a rien, un emplacement « Espace annonces du quartier » reste visible.

### 3.9 Appli installable
- Elle s'installe sur l'écran d'accueil (Android et iPhone), avec une icône « ✨ » sur dégradé violet.
- La version de recette a sa propre icône orange « UAT ».

## 4. Architecture technique

- **Interface** : une seule page HTML/JavaScript, sans framework ni dépendance, plus un service worker (notifications push) et un manifeste (installation). Elle est hébergée gratuitement sur **GitHub Pages**.
- **Données et règles** : **Supabase** (Postgres hébergé, offre gratuite).
  - Toutes les règles métier sont dans des **fonctions SQL** (correspondance, validation, conflits, délais, visibilité des coordonnées, droits admin).
  - Les tables sont fermées (Row Level Security sans règle d'accès). L'appli n'appelle que ces fonctions, qui vérifient chaque fois le code d'accès.
- **Notifications push** :
  - une fonction Supabase (Edge Function `magic-push`) chiffre et envoie les notifications au standard Web Push, sans dépendance ;
  - la base l'appelle automatiquement à chaque nouvelle notification ;
  - les clés de chiffrement sont générées automatiquement et stockées en base.
- **Environnements** :
  - **production** (`/app/`, branche `main`, base Supabase principale) ;
  - **recette / UAT** (`/uat/`, branche de développement, base Supabase de test, badge « UAT ») ;
  - un workflow GitHub Actions publie les deux à chaque modification ;
  - on peut installer les deux applis séparément sur un même téléphone.
- **Mise à jour de la base** : un script SQL unique, rejouable sans perte, lancé en 3 lignes depuis l'éditeur SQL de Supabase. Le script se télécharge lui-même depuis GitHub, ce qui évite les problèmes de copier-coller sur mobile.
- **Tests** : chaque version a été testée sur un Postgres local et dans un navigateur automatisé, avec plusieurs utilisateurs simultanés (admin, familles, nounou).

### Modèle de données (simplifié)
- `garde_codes` : personnes. Rôle (famille, nounou ou admin), nom, code, photo, actif, valeurs par défaut de la famille.
- `garde_slots` : le créneau d'une personne pour un jour. Type, heures de début et de fin ; pour une famille, nombre d'enfants, tarif, repas, téléphone, adresse.
- `garde_bookings` : une proposition ou garde entre une famille et une nounou pour un jour. Conditions figées au moment de la validation, et validation de chaque côté.
- `garde_notifs` : notifications. `garde_push_subs` : appareils abonnés aux notifications push.
- `garde_ideas` et `garde_idea_votes` : boîte à idées.
- `garde_config` : paramètres (encart publicitaire, clés des notifications push…).

## 5. Limites connues et points ouverts

- **Sécurité des accès** : un simple code par personne, sans mot de passe ni double authentification. Il n'y a pas de journal des actions, et un code partagé donne accès au compte.
- **Paiement** : l'appli calcule les montants mais ne gère ni le paiement, ni les déclarations (Pajemploi, CESU), ni les factures.
- **Pas de messagerie** intégrée entre une famille et une nounou.
- **Pas d'avis ou de notes** après une garde, ni de vérification des nounous (références, diplômes, casier).
- **Pas de rappel automatique** la veille ou le jour même d'une garde.
- **Pas de liste d'attente** ni de priorité quand plusieurs nounous valident.
- **Pas de gestion des enfants** (prénoms, âges, allergies, consignes) ni de documents.
- **Pas d'export** du récap (PDF, tableur) ni de synchronisation avec un agenda (Google, Apple).
- **Mises à jour** : les écrans se rafraîchissent toutes les 10 s, pas en temps réel.
- **Hébergement gratuit** : une base Supabase gratuite se met en pause après 7 jours d'inactivité (surtout la recette). Il n'y a pas de sauvegarde planifiée en dehors de Supabase.
- **Juridique et RGPD** : il n'y a ni mentions légales, ni politique de confidentialité, ni conditions d'utilisation, ni recueil de consentement. Les données sont personnelles (téléphones, adresses, photos, habitudes de garde d'enfants).
- **Monétisation** : un emplacement publicitaire existe (image et lien, sans pistage) ; aucune autre source de revenus pour l'instant.
- **Admin unique** : un seul code admin. Pas de rôle « modérateur », pas de statistiques d'usage.

## 6. Ce que j'attends de toi

1. Les **améliorations prioritaires** pour que les familles et les nounous adoptent vraiment l'appli au quotidien.
2. Les **risques** à traiter avant d'élargir à plus de familles (sécurité, RGPD, responsabilité, garde d'enfants).
3. Des **idées de fonctionnalités** différenciantes, simples à utiliser sur téléphone.
4. Des **pistes de modèle économique** compatibles avec une appli de quartier, non intrusive.
5. Pour chaque proposition : l'impact attendu, l'effort estimé (faible, moyen ou élevé) et l'ordre dans lequel les faire.
