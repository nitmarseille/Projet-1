# ✨ Magic Babysitt

Organiser la garde des enfants entre **familles** et **nounous**.
Chaque famille indique ses besoins, chaque nounou ses disponibilités ; chacun voit dans son calendrier qui correspond, et une garde est confirmée quand les deux l'ont validée.

- **Familles** → « ✨ Magic Babysitt — *nom de la famille* » : voient toutes les nounous (pas les autres familles).
- **Nounous** → « ✨ Magic Babysitt — *nom de la nounou* » : voient toutes les familles (pas les autres nounous).
- **Admin** : nomme les codes, change les photos, génère de nouveaux codes, ajoute, active ou désactive des familles / nounous.
- Listes triées de A à Z, les codes pas encore renommés (« Famille 3 », « Nounou 7 ») à la fin.

## Fonctionnalités

| | |
|---|---|
| 📅 Calendrier | Créneaux : Sortie d'école (17h30–19h30), Soirée (19h30–23h30), Soirée complète (17h30–23h30), ou **créneau spécial** aux heures choisies (fin après minuit possible). Une dispo couvre un besoin si ses heures l'englobent. On glisse le calendrier à gauche / à droite pour changer de mois. Un jour passé reste modifiable 7 jours. |
| 👶 Conditions | La famille indique le **nombre d'enfants**, le **tarif horaire proposé** et si le **repas de la nounou est inclus** ; la nounou les voit avant de valider. |
| 📞 Coordonnées | La famille indique son **téléphone** et l'**adresse de la garde** ; la nounou ne les voit que pour une garde confirmée, **à partir du jour même**. Modifiables à tout moment sans remettre la garde en cause. |
| 🗓️ À venir | Onglet listant les gardes confirmées, à valider, en attente, et ses créneaux encore sans garde. |
| 💡 Idées | Onglet boîte à idées : propositions anonymes (200 caractères), votes « + » sur les idées des autres. Seul l'admin voit les auteurs. |
| 📣 Annonces | Encart en haut de l'écran : l'admin y met une image et un lien (sinon emplacement vide). |
| ⛔ Actif / inactif | Un compte désactivé ne peut plus se connecter, disparaît des listes ; ses gardes à venir sont annulées avec notification. |
| 🧑‍🍼 Vignettes | Photo de profil (ou initiales) ; touche une vignette pour filtrer le calendrier sur cette personne. |
| 🔒 Validation | Les deux côtés valident → garde confirmée. Une famille peut valider plusieurs nounous : la première qui confirme l'emporte, les autres sont prévenues. |
| ❌ Annulation | Annuler une garde confirmée envoie une alerte spéciale (bandeau rouge, notification persistante, vibration). |
| 🔁 Récurrence | « Tous les mardis, sortie d'école, jusqu'au … » en une fois. |
| 📊 Récap | Sous le calendrier, pour le mois affiché : gardes confirmées, heures et montant (heures × tarif), par famille / nounou. |
| 🔔 Notifications | Popups dans l'appli + liste sous le calendrier + **notifications push** même appli fermée. |
| 📲 Appli | S'installe sur l'écran d'accueil (Android et iPhone). |

## Architecture

- `index.html`, `sw.js`, `manifest.webmanifest`, icônes : site statique servi par **GitHub Pages**.
- `supabase.sql` : base de données et toutes les règles, dans **Supabase**. Les tables sont fermées ; l'appli n'appelle que des fonctions qui vérifient le code d'accès.
- `supabase/functions/magic-push/index.ts` : fonction Supabase qui envoie les notifications push (Web Push, sans dépendance).

## Mise en place

1. **Base** : Supabase → SQL Editor → New query → coller les 3 lignes de `supabase-install.sql` (elles téléchargent et exécutent `supabase.sql`) → **Run**. Sur ordinateur, on peut aussi coller `supabase.sql` directement. Le résultat affiche les 21 codes (10 familles, 10 nounous, 1 admin). Relancer le script ne change ni les codes ni les données.
2. **Fonction push** : Supabase → Edge Functions → *Deploy a new function* → *Via Editor* → nom **`magic-push`** → coller `supabase/functions/magic-push/index.ts` → **Deploy**. Puis dans ses réglages, **désactiver « Verify JWT »** (c'est la base qui l'appelle, sans jeton).
3. **Site** : GitHub → Settings → Pages → branche `main`, dossier `/ (root)`.
4. Se connecter avec le **code admin** pour nommer les familles / nounous et partager les codes.

Les clés des notifications push sont générées automatiquement au premier lancement (stockées dans la base, jamais dans le dépôt).

> Sur iPhone, les notifications push ne marchent qu'une fois l'appli ajoutée à l'écran d'accueil (Safari → Partager → « Sur l'écran d'accueil »), puis ouverte depuis l'icône.

## Production et recette (UAT)

| Environnement | Adresse | Code source | Base Supabase |
|---|---|---|---|
| Production | https://nitmarseille.github.io/Projet-1/app/ (la racine `/Projet-1/` y redirige) | branche `main` | projet principal |
| Recette (UAT) | https://nitmarseille.github.io/Projet-1/uat/ | branche de développement | projet de test |

- Le workflow `.github/workflows/pages.yml` publie les deux à chaque push sur `main` ou sur la branche de développement (ou à la main : onglet *Actions* → *Publication (prod + UAT)* → *Run workflow*).
- Production (`/app/`) et recette (`/uat/`) sont dans deux dossiers séparés : elles s'installent comme **deux applis indépendantes** sur un même téléphone (icône « UAT » orange pour la recette).
- L'appli choisit sa base selon l'adresse (`/uat/` → base de test, voir `ENVS` dans `index.html`), affiche un badge **UAT** orange, et garde ses propres codes sur le téléphone : impossible de mélanger test et production.
- Mise en place : GitHub → *Settings → Pages → Source : GitHub Actions* ; puis *Settings → Environments → github-pages* : autoriser aussi la branche de développement à déployer.
- Base de test : un 2ᵉ projet Supabase, initialisé avec les mêmes 3 lignes de `supabase-install.sql`. Il utilise la fonction `magic-push` du projet principal pour les notifications push (rien à redéployer).
- Les projets Supabase gratuits se mettent en pause après 7 jours sans activité : la recette peut demander un clic sur *Restore* dans Supabase.
