# Mise en ligne du site apporteur d'affaires

Le site comporte 3 fichiers :

| Fichier | Rôle |
|---|---|
| `index.html` | Le site complet : programme, calculateur, espace apporteur, CRM |
| `supabase.sql` | La base de données sécurisée (à coller une seule fois dans Supabase) |
| `LISEZMOI.md` | Ce guide |

Tant que les clés Supabase ne sont pas renseignées, le site fonctionne en **mode démo**.
Les données sont alors fictives et restent dans votre navigateur. Pour essayer, ouvrez
simplement `index.html`, puis passez de « Conseiller » à « Apporteur » avec le sélecteur en haut.

## Qui voit quoi

- **Visiteur** : le programme, le calculateur (France, Suisse, Espagne) et la FAQ.
- **Apporteur** (compte créé sur le site) : son espace. Il peut ajouter des recommandations,
  mettre à jour ses coordonnées et suivre ses ventes : étape, lien de l'annonce, prix,
  vos messages, historique et rémunération estimée. Il ne voit **que ses propres dossiers**
  et ne peut pas modifier le suivi.
- **Vous (conseiller)** : le CRM, avec tous les apporteurs, toutes les recommandations,
  les filtres, la fiche de suivi, le calcul de rémunération, les totaux à verser et les réglages.

Ce cloisonnement est appliqué **par la base de données elle-même** (Row Level Security).
Il ne dépend donc pas d'un code caché dans la page. Votre « code d'accès » au CRM, c'est votre
e-mail et votre mot de passe : le compte qui porte le rôle `admin`.

## Mise en ligne (environ 15 minutes, gratuit)

### 1. Créer la base (Supabase)
1. Créez un compte gratuit sur https://supabase.com, puis un nouveau projet (région Europe).
2. Ouvrez **SQL Editor**, puis **New query**. Collez tout le contenu de `supabase.sql` et cliquez sur **Run**.
3. Ouvrez **Project Settings**, puis **API**. Copiez la **Project URL** et la clé **anon public**.

### 2. Brancher le site
Dans `index.html`, en haut du fichier, remplissez :
```js
window.CONFIG = {
  SUPABASE_URL: "https://xxxx.supabase.co",
  SUPABASE_ANON_KEY: "eyJhbGciOi..."
};
```
La clé « anon » est faite pour être publique. La sécurité repose sur les règles de `supabase.sql`.
N'utilisez **jamais** la clé `service_role` dans le site.

### 3. Héberger le site
Glissez le dossier sur https://app.netlify.com/drop, ou utilisez Vercel, OVH ou un autre hébergeur.
Vous obtenez une adresse que vous pouvez relier à votre propre nom de domaine.

Dans Supabase, ouvrez **Authentication**, puis **URL Configuration**. Mettez l'adresse
de votre site dans **Site URL**. C'est ce qui fait fonctionner les e-mails de confirmation
et de mot de passe oublié.

### 4. Activer votre accès conseiller
1. Sur votre site, onglet **Connexion**, puis **Devenir apporteur** : créez votre propre compte.
2. Dans Supabase, ouvrez **SQL Editor** et exécutez :
   ```sql
   update public.profiles set role = 'admin' where email = 'votre.email@exemple.com';
   ```
3. Reconnectez-vous : le menu **CRM** apparaît.

### 5. Personnaliser
Dans **CRM**, puis **Réglages**, renseignez votre nom affiché, votre téléphone, votre e-mail,
votre part réseau par défaut et vos mentions légales (carte pro, RSAC…).

## Le calcul de rémunération

```
Honoraires HT     = Prix × Honoraires TTC % ÷ (1 + TVA)
Base              = Honoraires HT                  (scénario A : vous vendez)
                  = Honoraires HT × ma part %      (scénario B : agent partenaire)
Honoraires nets   = Base × ma part réseau %
Apporteur         = Honoraires nets × 10 %
```

Valeurs par défaut, toutes modifiables dossier par dossier dans le CRM :

| Pays | TVA | Honoraires TTC |
|---|---|---|
| France | 20 % | 5 % |
| Suisse | 8,1 % | 3 % |
| Espagne | 21 % | 4 % |

Par défaut, votre part réseau est de 70 % et votre part en cas de partage de 30 %.
**Ajustez-les à votre plan de commission réel.**

## À vérifier avant de diffuser
- Faites valider vos mentions légales (statut, carte professionnelle) par votre réseau ou votre employeur.
- Préparez une convention écrite d'apporteur d'affaires pour chaque pays. En France, respectez la loi Hoguet :
  l'apporteur se contente de transmettre un contact.
- Le site enregistre des données personnelles de vendeurs. Ajoutez une mention RGPD/LPD (finalité, durée
  de conservation, contact) dans les mentions légales.
