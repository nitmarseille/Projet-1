# Garde des enfants — parent ↔ nounou

Mini service pour organiser la garde : le parent indique ses **besoins**, la nounou ses **disponibilités**, chacun voit si l'autre correspond, puis chacun verrouille le créneau.

- **Interface** : `index.html`, une seule page statique, servie par GitHub Pages.
- **Données et règles** : Supabase (base Postgres gratuite). Les règles (correspondance, verrouillage, annulation, codes d'accès) sont dans des fonctions SQL : personne ne peut tricher en modifiant la page.

## Mise en place (une seule fois)

1. Créer un projet sur [supabase.com](https://supabase.com).
2. **SQL Editor → New query** : coller le contenu de `supabase.sql` tel quel, puis **Run**.
   Ensuite, dans une nouvelle requête, choisir les codes d'accès :
   ```sql
   update garde_keys set code = 'mon-code-parent' where role = 'parent';
   update garde_keys set code = 'mon-code-nounou' where role = 'nounou';
   ```
3. **Project Settings → API** : copier la *Project URL* et la clé *anon public*, puis les mettre dans `index.html` (`SUPABASE_URL`, `SUPABASE_KEY`). La clé « anon » est faite pour être publique : elle ne donne accès qu'aux fonctions de l'appli, pas aux tables.
4. GitHub → **Settings → Pages** : servir la branche `main`, dossier `/ (root)`.

Pour changer un code d'accès plus tard, relancer la même requête `update garde_keys …` dans le SQL Editor.

> Choisis des codes longs (pas « 1234 ») : c'est la seule protection d'accès.

## Créneaux

| Choix | Horaires |
|---|---|
| Sortie d'école | 17h30 – 19h30 |
| Soirée | 19h30 – 23h30 |
| Soirée complète | 17h30 – 23h30 (les deux) |

Une dispo « soirée complète » de la nounou couvre n'importe quel besoin. Si le parent a besoin de la soirée complète et que la nounou n'offre qu'une moitié, c'est un match **partiel** (pas verrouillable).

## Fonctionnement

1. Chacun touche un jour du calendrier et choisit son créneau.
2. Quand ça correspond, la case passe au vert et le bouton **🔒 Valider ce créneau** s'active.
3. Quand **les deux** ont validé → rendez-vous **confirmé** (notification aux deux).
4. Un créneau verrouillé ne peut plus être modifié. Annuler un rendez-vous confirmé envoie une **notification d'annulation spécifique** à l'autre : bandeau rouge à acquitter, notification navigateur persistante, vibration sur téléphone.
5. Si quelqu'un modifie son créneau alors que l'autre avait déjà validé, la validation de l'autre est retirée et il en est prévenu.

L'appli se met à jour toute seule toutes les 10 s quand elle est ouverte. Les notifications navigateur demandent l'autorisation via le bouton « Activer les notifications ».
