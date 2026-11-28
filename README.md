# Garde des enfants — parent ↔ nounou

Mini service pour organiser la garde : le parent indique ses **besoins**, la nounou ses **disponibilités**, chacun voit si l'autre correspond, puis chacun verrouille le créneau.

## Lancer

```bash
node server.js          # Node 18+, aucune dépendance
# → http://localhost:3000
```

Codes d'accès (par défaut `parent` et `nounou`, **à changer** dès que le service est en ligne) :

```bash
KEY_PARENT=monCodeSecret KEY_NOUNOU=autreCode PORT=3000 node server.js
```

Les données sont dans `data/data.json` (ou dans le fichier indiqué par `DATA_FILE`).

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

Les notifications navigateur demandent l'autorisation via le bouton « Activer les notifications ». L'appli se met à jour toute seule toutes les 10 s.
