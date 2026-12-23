# Recherche Travelport Air v11 en préproduction

Cette branche dépend de feature/backend-mpepo. La recherche GDS est en lecture seule. Les autres routes restent des simulations. Aucun PNR, aucune émission, aucun débit. Ne jamais envoyer une offre de préproduction à /v1/bookings. Avant toute réservation réelle, intégrer AirPrice et les références de l’offre côté serveur.

## Test Windows

Depuis la racine du dépôt, sélectionner la branche après avoir sauvegardé le travail local.

```powershell
git fetch origin
git switch feature/travelport-search
cd backend
py -3.12 -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
.\.venv\Scripts\python.exe -m pytest -q
.\.venv\Scripts\python.exe run_travelport.py
```

Depuis un terminal interactif, saisir les cinq valeurs du compte de préproduction ou les injecter comme variables d’environnement par un gestionnaire de secrets. Le lanceur masque la frappe. Arrêter avec Ctrl+C. Ne jamais copier ces valeurs dans Flutter, un ticket, Git, une capture ou le chat.

| Variable | Valeur |
|---|---|
| TRAVELPORT_CLIENT_ID | Identifiant OAuth |
| TRAVELPORT_CLIENT_SECRET | Secret OAuth |
| TRAVELPORT_USERNAME | Identité TripServices |
| TRAVELPORT_PASSWORD | Mot de passe de cette identité |
| TRAVELPORT_ACCESS_GROUP | Access Group associé au PCC, distinct du code PCC |

Le serveur utilise https://auth.pp.travelport.net/oauth/token et https://api.pp.travelport.net/11/air/catalog/search/catalogproductofferings sans redirection. Vérifier les paramètres du compte avec Travelport si les domaines provisionnés diffèrent. [OAuth](https://support.travelport.com/webhelp/JSONAPIs/Airv11/Content/GeneralProject/Oauth.htm) · [Search](https://support.travelport.com/webhelp/JSONAPIs/Airv11/Content/Air11/Search/APIRef_Search.htm).

Dans un second terminal PowerShell, effectuer une recherche. Cette étape consomme le quota de préproduction.

```powershell
$trip = @{
    origin = "FIH"
    destination = "NBO"
    departure = (Get-Date).AddDays(30).ToString("yyyy-MM-dd")
    adults = 1
    cabin = "Economy"
}
Invoke-RestMethod -Method Post -Uri http://127.0.0.1:8000/v1/flights/travelport/search -ContentType application/json -Body ($trip | ConvertTo-Json) | ConvertTo-Json -Depth 10
```

Ajouter inbound au format yyyy-MM-dd pour le retour. Le catalogue actuel limite les aéroports aux huit villes de Mpepo. Le montant total est une chaîne décimale dans la devise reçue. Le serveur demande 25 offres par page et renvoie au plus 50 itinéraires. Les horaires sont locaux aux aéroports. Les billets séparés ne sont pas combinés. Une liste vide indique une liste vide explicite du fournisseur. Une réponse non reconnue ne déclenche aucune simulation de remplacement.

## Flutter

Après initialisation du projet mobile selon le README, exécuter dans apps/mobile sur émulateur Android.

```powershell
flutter run --dart-define=TRAVELPORT_PP=true
```

Sur téléphone Android relié en USB, utiliser adb reverse tcp:8000 tcp:8000 puis ajouter --dart-define=API_URL=http://127.0.0.1:8000. Cette option ne contient aucun secret. Le mode local est réservé à une machine de test isolée. En mode Firebase, la route requiert un jeton ID utilisateur et le client Flutter doit encore gérer cette connexion.

## Diagnostic

- 401 signifie que la session Mpepo est invalide ou absente en mode Firebase.
- 422 indique un trajet invalide. 429 indique la limite locale de 30 recherches par minute et par processus.
- 502 indique un refus du fournisseur ou une réponse inexploitable. Vérifier les droits GDS et le groupe d’accès.
- 503 indique une configuration manquante ou une limite fournisseur. 504 indique un délai dépassé.

Le cache OAuth est local au processus. Utiliser une seule instance pour cet essai. Ne pas exposer le mode local sur Internet. Les tests automatisés emploient un transport HTTP simulé. Vérifier avec un compte de préproduction les formats retournés et les tarifs avant d’élargir le périmètre.
