# ✨ Magic Babysitt

Organiser la garde des enfants entre **familles** et **nounous**, au sein de **cercles de confiance** (copains, école, quartier, centre aéré…).
Chaque famille indique ses besoins, chaque nounou ses disponibilités ; chacun voit dans son agenda qui correspond dans ses cercles, et une garde est confirmée quand les deux l'ont validée.

## Comptes et cercles

- **Connexion** : e-mail + mot de passe (adresse confirmée par e-mail) ou Google, via Supabase Auth.
- **Une personne = un compte = un rôle** (famille ou nounou), choisi à l'inscription et définitif.
- **Familles** : inscription libre ; un cercle personnel « 🏠 Les nounous de … » est créé automatiquement.
- **Nounous** : inscription uniquement avec le **lien d'invitation** d'une famille (usage unique, 7 jours ; on sait qui a invité qui).
- **Cercles** : créés par les familles, qui en sont toutes co-propriétaires (inviter / retirer familles et nounous, renommer). Une famille ne voit que les nounous de ses cercles, une nounou que les besoins des familles de ses cercles ; les familles ne voient pas les besoins des autres familles, les nounous ne se voient pas entre elles.
- **Admin** : droits en plus d'un compte famille ou nounou. L'admin principal est défini par une ligne SQL hors du dépôt (`garde_config.root_admin_email`) ; il peut nommer d'autres admins. Onglet 🛡️ : comptes (actif / inactif, admin, nom, photo), cercles, **journal des actions**, encart publicitaire.
- **Journal des actions** (`garde_audit`) : connexions, créneaux, validations, retraits, annulations, positionnements, cercles, invitations, actions d'admin, tâches automatiques. Alimenté par les fonctions SQL, impossible à modifier (même pour le super-utilisateur, sauf la purge après 1 an), consultable par les admins avec filtres (catégorie, personne, recherche) et pagination.
- **Pages légales** (`legal/`) : mentions légales, CGU, politique de confidentialité, acceptation obligatoire à l'inscription (version et date enregistrées).
- **RGPD** : depuis le profil (même pour un compte désactivé), **exporter mes données** (fichier JSON) et **supprimer mon compte** (gardes à venir annulées avec notification, gardes passées conservées chez l'autre partie sous « Compte supprimé », nom retiré du journal).
- **Aide** : `aide.html`, guide complet et FAQ de cas concrets, accessible depuis l'appli (lien « ❓ Aide »).

## Fonctionnalités

| | |
|---|---|
| 📅 Agenda | Sortie d'école (17h30–19h30), Soirée (19h30–23h30), Soirée complète (17h30–23h30) ou **créneau spécial**. Une dispo couvre un besoin si ses heures l'englobent. Glisser pour changer de mois. Un jour passé reste modifiable 7 jours. |
| 👶 Conditions | Nombre d'enfants, tarif horaire net proposé, repas inclus ; la nounou les voit avant de valider. |
| 📞 Coordonnées | Téléphone et adresse de la famille transmis à la nounou seulement pour une garde confirmée, à partir du jour même. |
| 🔒 Validation | En deux temps ; annulation d'une garde confirmée = alerte spécifique. |
| 🆕 Nouveaux besoins | Quand une famille ajoute un besoin, les nounous de ses cercles sont prévenues (appli + push) ; une seule notification groupée pour un créneau récurrent. Bouton **🙋 Je me positionne** : crée ou élargit la dispo de la nounou et valide en un toucher. |
| ⚠️ Urgent | Besoin qui commence dans moins de 48 h : alerte renforcée, carte « Besoins urgents » chez les nounous, case orange dans l'agenda. Relance automatique (pg_cron, toutes les 15 min) si un besoin entre dans les 48 h sans nounou confirmée. |
| 🗓️ À venir | Gardes confirmées, à valider, en attente, créneaux sans garde. |
| 👥 Cercles | Membres, invitations (WhatsApp, SMS, e-mail, copier), création de cercles avec suggestions. |
| 💡 Idées | Boîte à idées anonyme (200 caractères) avec votes « + ». |
| 📊 Récap | Gardes, heures et montant du mois, par partenaire. |
| 📄 Pack administratif | Récap PDF d'un mois choisi, une page A4 par partenaire : employeur et salarié(e), jours, horaires, heures par jour et total, tarif net, montant indicatif, repas fournis, encadré « Pour la déclaration (Pajemploi / CESU) » et mentions (montants indicatifs, déclaration à la charge de l'employeur). Sans dépendance : page d'impression dédiée, puis « Enregistrer en PDF ». |
| 🔔 Notifications | Popups, liste, notifications push (fonction Supabase `magic-push`). |
| 📲 Appli | Installable sur l'écran d'accueil. |

## Architecture

- `index.html`, `app.css`, `app.js`, `sw.js`, `manifest.webmanifest`, icônes, `legal/` : site statique (GitHub Pages).
- `vendor/supabase-js-2.119.0.js` : bibliothèque Supabase, **copie locale à version figée** (licence MIT, voir `vendor/supabase-js-LICENSE`).
- `supabase.sql` : schéma et règles métier en fonctions SQL ; tâches planifiées pg_cron (relances des besoins urgents, purge selon les durées de conservation). Elles identifient l'utilisateur par `auth.uid()` ; les tables sont fermées (RLS) ; seules les fonctions sont appelables, par un utilisateur connecté. Script rejouable sans perte de données.
- `supabase/functions/magic-push/index.ts` : envoi des notifications push (Web Push, sans dépendance).

## Mise en place

Voir **[docs/configuration-supabase.md](docs/configuration-supabase.md)** : installation de la base (3 lignes de `supabase-install.sql`), admin principal, e-mail + mot de passe, envoi des e-mails par Gmail, connexion Google.
Fonction push : Supabase → Edge Functions → *Deploy a new function* → *Via Editor* → nom `magic-push` → coller `supabase/functions/magic-push/index.ts` → Deploy, puis désactiver « Verify JWT ».

## Production et recette (UAT)

| Environnement | Adresse | Code source | Base Supabase |
|---|---|---|---|
| Production | https://nitmarseille.github.io/Projet-1/app/ (la racine y redirige) | branche `main` | projet principal |
| Recette (UAT) | https://nitmarseille.github.io/Projet-1/uat/ | branche de développement | projet de test |

Le workflow `.github/workflows/pages.yml` publie les deux à chaque push. L'appli choisit sa base selon l'adresse, affiche un badge **UAT** en recette, et les deux s'installent comme deux applis distinctes (icône orange « UAT » pour la recette).
