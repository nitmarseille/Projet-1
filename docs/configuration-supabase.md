# Configuration de Supabase (comptes, e-mails, Google)

À faire **dans chaque projet Supabase** : d'abord la recette (UAT), puis la production au moment de la mise en prod.

| | Recette (UAT) | Production |
|---|---|---|
| Projet Supabase | `gmamkzcakqiwbzkjmmua` | `elrirlcfozrgsebhorqj` |
| Adresse de l'appli | `https://nitmarseille.github.io/Projet-1/uat/` | `https://nitmarseille.github.io/Projet-1/app/` |

---

## 1. Installer la base

SQL Editor → New query → coller les 3 lignes de `supabase-install.sql` → **Run**.

Puis, dans une nouvelle requête, définir l'**administrateur principal** (cette adresse n'est jamais dans le code) :

```sql
insert into garde_config (key, value) values ('root_admin_email', 'ton.adresse@exemple.fr')
on conflict (key) do update set value = excluded.value;
```

L'admin principal crée ensuite son compte normalement dans l'appli (comme famille), et retrouve l'onglet 🛡️ Admin. Il peut donner les droits d'admin à d'autres comptes.

## 2. Connexion par e-mail et mot de passe

**Authentication → Sign In / Providers → Email** :
- *Enable Email provider* : activé
- *Confirm email* : **activé** (l'adresse doit être confirmée par un lien)
- *Minimum password length* : 8

**Authentication → URL Configuration** :
- *Site URL* : l'adresse de l'appli (tableau ci-dessus)
- *Redirect URLs* : ajouter la même adresse

## 3. Envoi des e-mails avec Gmail (gratuit)

1. Créer une adresse Gmail **dédiée** à l'appli (par exemple `magic.babysitt@gmail.com`).
2. Sur ce compte Google : *Sécurité* → activer la **validation en deux étapes**.
3. Puis *Sécurité* → **Mots de passe des applications** → créer un mot de passe nommé « Supabase » (16 lettres, à copier).
4. Supabase → **Authentication → Emails → SMTP Settings** → *Enable custom SMTP* :
   - Sender email : l'adresse Gmail dédiée
   - Sender name : `Magic Babysitt`
   - Host : `smtp.gmail.com`
   - Port : `465`
   - Username : l'adresse Gmail dédiée
   - Password : le mot de passe d'application (pas le mot de passe du compte), **collé sans les espaces** : Google l'affiche en 4 groupes (`abcd efgh ijkl mnop`), il faut saisir `abcdefghijklmnop`, sinon Gmail répond `535 Username and Password not accepted`
5. **Authentication → Rate Limits** : passer *Emails sent per hour* à 30 (Gmail en accepte environ 500 par jour).

Pour passer plus tard sur Resend avec un nom de domaine : il suffit de changer ces réglages SMTP, sans toucher au code.

### E-mails en français (recommandé)

**Authentication → Emails → Templates** :

**Confirm signup** — Sujet : `Confirme ton adresse — Magic Babysitt`
```html
<h2>Bienvenue sur ✨ Magic Babysitt !</h2>
<p>Clique sur le lien ci-dessous pour confirmer ton adresse e-mail :</p>
<p><a href="{{ .ConfirmationURL }}">Confirmer mon adresse</a></p>
<p>Si tu n'as pas créé de compte, ignore cet e-mail.</p>
```

**Reset password** — Sujet : `Nouveau mot de passe — Magic Babysitt`
```html
<h2>Mot de passe oublié ?</h2>
<p>Clique sur le lien ci-dessous pour choisir un nouveau mot de passe :</p>
<p><a href="{{ .ConfirmationURL }}">Choisir un nouveau mot de passe</a></p>
<p>Si tu n'as rien demandé, ignore cet e-mail : ton mot de passe ne change pas.</p>
```

## 4. Connexion avec Google

Un seul identifiant Google sert aux deux projets (recette et production). Le bouton « Continuer avec Google » n'apparaît dans l'appli que lorsque Google est activé dans le projet Supabase concerné.

1. [console.cloud.google.com](https://console.cloud.google.com), connecté avec la Gmail de l'appli → sélecteur de projet → **Nouveau projet** « Magic Babysitt ».
2. Menu ☰ → **API et services → Écran de consentement OAuth** (ou **Google Auth Platform**) → **Commencer** :
   - Nom de l'application : `Magic Babysitt` ; e-mail d'assistance : la Gmail de l'appli
   - Cible : **Externe** ; coordonnées : la Gmail de l'appli → **Créer**
3. **Identité de la marque** (*Branding*) → **Domaines autorisés** : ajouter `gmamkzcakqiwbzkjmmua.supabase.co` et `elrirlcfozrgsebhorqj.supabase.co`. Les liens (page d'accueil, règles de confidentialité, conditions) sont facultatifs tant que l'appli n'est pas validée par Google.
4. **Accès aux données** (*Data access*) : garder uniquement `email`, `profile`, `openid` (rien d'autre : pas de validation Google nécessaire).
5. **Clients → Créer un client** :
   - Type : **Application Web** ; nom : `Magic Babysitt`
   - **URI de redirection autorisés** : `https://gmamkzcakqiwbzkjmmua.supabase.co/auth/v1/callback` et `https://elrirlcfozrgsebhorqj.supabase.co/auth/v1/callback`
   - **Créer**, puis copier l'**ID client** et le **code secret** (le secret ne s'affiche qu'une fois : le noter dans un endroit sûr)
6. **Audience** : tant que l'appli est en **Test**, seules les adresses ajoutées dans *Utilisateurs test* (100 maximum) peuvent se connecter avec Google. Pour ouvrir à tous : **Publier l'application** (passage « En production » ; avec les seuls champs email/profile/openid, aucune validation n'est demandée).
7. Dans **chaque** projet Supabase → **Authentication → Sign In / Providers → Google** : activer, coller l'ID client et le code secret, **Save**.

L'écran Google affiche « Continuer vers ….supabase.co » : c'est normal sans nom de domaine personnalisé.

Un même e-mail donne toujours le même compte : se connecter avec Google après s'être inscrit par e-mail et mot de passe (ou l'inverse) retombe sur le même compte, si l'adresse a été confirmée.

## 5. Vérifier

1. Ouvrir l'appli, créer un compte famille, confirmer l'e-mail, se connecter.
2. Onglet 👥 Cercles → « Inviter une nounou » → ouvrir le lien sur un autre téléphone ou en navigation privée → créer le compte nounou.
3. Ajouter un besoin côté famille et vérifier que la nounou le voit.
