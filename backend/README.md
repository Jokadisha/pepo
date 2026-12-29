# API Mpepo 0.2

Les routes de démonstration sont séparées des appels externes Travelport PP décrits plus bas. Utiliser des noms et coordonnées fictifs. En mode démo, les tarifs, horaires, services, paiements et remboursements sont simulés. Aucun numéro de carte, code PIN ou OTP à transmettre.

## Démarrage

Suivre le [guide Windows](../README.md). Depuis backend avec Python 3.12 et les dépendances de requirements.txt, exécuter les commandes suivantes.

```sh
python -m pytest -q
python -m uvicorn app.main:app --host 127.0.0.1 --port 8000
```

Ouvrir [Swagger](http://127.0.0.1:8000/docs) ou [OpenAPI](http://127.0.0.1:8000/openapi.json). GET /health indique le mode d'authentification, sans tester la disponibilité de la base.

## Parcours dans Swagger

Toutes les opérations suivantes commencent par /v1. Utiliser un UUID neuf par intention de réservation et conserver cet UUID en cas de nouvelle tentative. Sous PowerShell, [guid]::NewGuid() en produit un.

1. GET /airports?q=Kin et GET /services renvoient le catalogue. Les extras sont facturés une fois par adulte pour le voyage entier.
2. POST /flights/search reçoit uniquement l’objet trip ci-dessous avec une date future dans les 364 prochains jours. Le calendrier suit Kinshasa. Pour un aller-retour, ajouter inbound avec une date postérieure au départ.
3. POST /flights/quote reçoit trip, slot et services. POST /bookings reçoit le corps entier suivant après mise à jour de la date et de l’UUID. Le montant de référence vaut 145 USD plus 45 USD pour le salon.

```json
{
  "trip":{"origin":"FIH","destination":"FBM","adults":1,"cabin":"Economy","departure":"2027-01-12"},
  "slot":0,
  "services":["lounge"],
  "expected_total":190,
  "request_id":"70973104-6348-4c7e-ade7-e4142c4c6777"
}
```

4. Reprendre id de la réponse comme {id}. PUT /bookings/{id}/passengers attend un voyageur par adulte.

```json
{"passengers":[{"given_name":"Demo","family_name":"Test"}]}
```

5. POST /bookings/{id}/payments/simulate confirme le dossier pendant les 15 minutes suivant sa création. Utiliser une deuxième clé UUID pour cette opération. Les méthodes sont mpesa, airtel_money, orange_money et card.

```json
{"method":"mpesa","currency":"USD","expected_total":190,"request_id":"3645c598-9e3f-4339-98e5-06062a9632de"}
```

6. GET /bookings/{id}/receipt renvoie le reçu fictif. GET /bookings/{id} retourne le détail. GET /bookings accepte limit et after avec le curseur next, par ordre d’UUID.
7. GET /me/rewards crédite un point fictif par USD confirmé. GET /me/notifications retourne les événements de chaque page de dossiers, sans envoi SMS ou e-mail. POST /bookings/{id}/cancel annule et simule le remboursement intégral, points compris. Un dossier expiré ne peut plus être payé.
8. GET /me lit le profil. PUT /me le remplace avec par exemple {"display_name":"Test","home":"FIH","language":"fr"}.

Les dates techniques sont en secondes Unix. Une erreur 409 signale un conflit de prix, de statut ou de clé. Lire le dossier avant de réessayer. Une erreur 422 signale un contenu invalide.

## Authentification et stockage

Par défaut MPEPO_STORE=local utilise un compte partagé et MPEPO_DB permet de choisir le chemin SQLite. Réserver ce mode au poste local.

Pour Firestore, créer un projet Firebase de test, activer Authentication et la base Firestore par défaut. Accorder au serveur les droits nécessaires sur ce projet via les identifiants Google par défaut. Préférer une identité de service attachée au serveur. Ne jamais inclure de clé privée dans Flutter ou Git. Examiner les règles existantes avant d'intégrer infrastructure/firebase/firestore.rules. Le SDK Admin passe par les autorisations serveur. Les dossiers sont placés sous mpepo_v1/{empreinte_uid}/bookings/{id}. Les anciennes simulations anonymes mpepo_demo restent séparées.

```powershell
$env:MPEPO_STORE="firebase"
$env:GOOGLE_CLOUD_PROJECT="ID_DU_PROJET"
.\.venv\Scripts\python.exe -m uvicorn app.main:app --host 127.0.0.1 --port 8000
```

Inscription, connexion et récupération du mot de passe relèvent du SDK Firebase Auth client. Fournir le jeton ID courant dans Authorization: Bearer <token> pour les profils et les dossiers. Le frontend actuel doit encore intégrer cette étape. La recherche et les devis sont publics.

## Vérification et conteneur

Depuis la racine, avec Java 21, Node 22 et Python actif, lancer le test d’intégration isolé. Ce test remplace uniquement l’identité, les transactions sont envoyées à l’émulateur Firestore.

```sh
npx --yes firebase-tools@14 emulators:exec --project demo-mpepo --only firestore "cd backend && python -m pytest -q"
docker build -t mpepo-api ./backend
```

L’image attend Firebase par défaut. Avant toute exposition publique, prévoir HTTPS, limitation de débit, surveillance, politique de conservation des données et tests Firebase sur un projet dédié. Ne jamais raccorder la confirmation simulée à une émission réelle. Pour commercialiser, intégrer les offres et PNR du fournisseur aérien, la confirmation du prestataire de paiement côté serveur, le rapprochement et les règles de remboursement de chaque tarif.

## Travelport Air v11

[Tester Travelport en préproduction](TRAVELPORT.md). Le paiement Visa et Mastercard de test est désactivé par défaut. Les parcours de test sont séparés de la réservation et du paiement simulés.
