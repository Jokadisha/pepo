# Mpepo • Démonstrateur mobile

Recherche et réservation simulées au départ de Kinshasa et de sept autres villes africaines. Aucun tarif réel, paiement, PNR ou billet. Les horaires sont fictifs. Le serveur recalcule le total en USD et déduplique les requêtes par UUID.

## Monorepo par fonctionnalité

- `apps/mobile/lib/features/search` contient le formulaire et la navigation.
- `apps/mobile/lib/features/bookings` contient les offres et la confirmation.
- `apps/mobile/lib/core` centralise les appels HTTP.
- `backend/app/features/flights` et `bookings` exposent les deux routes FastAPI.
- `infrastructure/firebase` contient la règle Firestore de la collection de test.

## Démarrage sous Windows

Dans PowerShell depuis la racine avec Python 3.12, lancer le serveur local.

```powershell
cd backend
py -3.12 -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
.\.venv\Scripts\python.exe -m pytest -q
.\.venv\Scripts\python.exe -m uvicorn app.main:app --port 8000
```

Ouvrir http://127.0.0.1:8000/docs pour tester les routes. La mémoire du processus est vidée au redémarrage.

Dans un deuxième terminal à la racine avec Flutter stable et un émulateur Android démarré, générer les projets natifs puis démarrer l’application.

```powershell
cd apps/mobile
dart bootstrap.dart
flutter pub get
flutter analyze lib test
flutter test
flutter run
```

Pour un téléphone Android connecté en USB, utiliser ces commandes à la place du dernier lancement.

```powershell
adb reverse tcp:8000 tcp:8000
flutter run --dart-define=API_URL=http://127.0.0.1:8000
```

Sur simulateur iOS, utiliser macOS et Xcode avec la même URL locale. Le script génère les dossiers natifs manquants et autorise HTTP pour le débogage Android. Avant une distribution, configurer les identifiants définitifs, la signature, la permission INTERNET du manifeste principal Android et une API HTTPS.

## Vérification manuelle

Choisir Kinshasa vers Lubumbashi, aller-retour, deux adultes en économie. La première offre doit afficher 580 USD. Confirmer et retrouver la référence DEMO dans Mes voyages. Cette liste reste en mémoire sur le téléphone pendant la session uniquement.

## Firestore facultatif

Réserver cette API à un environnement local isolé. Pour tester la persistance, utiliser un projet Firebase de développement avec Firestore et des identifiants Google par défaut disponibles uniquement côté serveur. Définir MPEPO_STORE=firebase et GOOGLE_CLOUD_PROJECT dans le terminal du serveur avant le démarrage. Garder tout fichier de compte de service hors du dépôt. Le SDK Admin écrit dans mpepo_demo. La règle fournie interdit les accès clients directs et doit être intégrée aux règles du projet de test avant utilisation.

Avant exposition publique, ajouter Firebase Auth avec contrôle du propriétaire, limitation de débit et historique par compte. Remplacer les données fictives par un fournisseur aérien avec revalidation du prix et gestion du PNR avant tout paiement.
