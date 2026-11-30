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

1. [console.cloud.google.com](https://console.cloud.google.com) → créer un projet « Magic Babysitt ».
2. **API et services → Écran de consentement OAuth** :
   - Type : *Externe*
   - Nom de l'application : `Magic Babysitt`, adresse d'assistance : l'adresse Gmail dédiée
   - Liens : page d'accueil = adresse de l'appli ; règles de confidentialité = `…/legal/confidentialite.html` ; conditions d'utilisation = `…/legal/cgu.html`
   - Champs d'application : uniquement `email`, `profile`, `openid` (par défaut)
   - Tant que l'appli est en mode *Test*, ajouter les adresses des testeurs dans *Utilisateurs test* (100 maximum) ; passer en *Production* pour ouvrir à tous.
3. **API et services → Identifiants → Créer des identifiants → ID client OAuth** :
   - Type : *Application Web*
   - *URI de redirection autorisés* : `https://gmamkzcakqiwbzkjmmua.supabase.co/auth/v1/callback` (recette) et, plus tard, `https://elrirlcfozrgsebhorqj.supabase.co/auth/v1/callback` (production)
   - Copier l'**ID client** et le **code secret**.
4. Supabase → **Authentication → Sign In / Providers → Google** : activer, coller l'ID client et le code secret, enregistrer.

Un même e-mail donne toujours le même compte : se connecter avec Google après s'être inscrit par e-mail et mot de passe (ou l'inverse) retombe sur le même compte, si l'adresse a été confirmée.

## 5. Vérifier

1. Ouvrir l'appli, créer un compte famille, confirmer l'e-mail, se connecter.
2. Onglet 👥 Cercles → « Inviter une nounou » → ouvrir le lien sur un autre téléphone ou en navigation privée → créer le compte nounou.
3. Ajouter un besoin côté famille et vérifier que la nounou le voit.
