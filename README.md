# ✨ Magic Babysitt

Organiser la garde des enfants entre **familles** et **nounous**.
Chaque famille indique ses besoins, chaque nounou ses disponibilités ; chacun voit dans son calendrier qui correspond, et une garde est confirmée quand les deux l'ont validée.

- **Familles** → « ✨ Magic Babysitt — *nom de la famille* » : voient toutes les nounous (pas les autres familles).
- **Nounous** → « ✨ Magic BBsit — *nom de la nounou* » : voient toutes les familles (pas les autres nounous).
- **Admin** : nomme les codes, change les photos, génère de nouveaux codes, ajoute des familles / nounous.

## Fonctionnalités

| | |
|---|---|
| 📅 Calendrier | Créneaux : Sortie d'école (17h30–19h30), Soirée (19h30–23h30), Soirée complète (17h30–23h30). |
| 🧑‍🍼 Vignettes | Photo de profil (ou initiales) ; touche une vignette pour filtrer le calendrier sur cette personne. |
| 🔒 Validation | Les deux côtés valident → garde confirmée. Une famille peut valider plusieurs nounous : la première qui confirme l'emporte, les autres sont prévenues. |
| ❌ Annulation | Annuler une garde confirmée envoie une alerte spéciale (bandeau rouge, notification persistante, vibration). |
| 🔁 Récurrence | « Tous les mardis, sortie d'école, jusqu'au … » en une fois. |
| 📊 Récap | Sous le calendrier, pour le mois affiché : gardes confirmées et heures, par famille / nounou. |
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
