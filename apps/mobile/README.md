# Mpepo mobile · refonte Bookingspace

[Installation PowerShell](../../README.md) · [Travelport PP](../../backend/TRAVELPORT.md)

Utiliser Flutter stable récent et Dart 3.8 ou supérieur. À partir de ce dossier, lancer les commandes suivantes après le démarrage de FastAPI.

```powershell
dart bootstrap.dart
flutter pub get
flutter analyze lib test
flutter test
flutter run
```

Avec un téléphone Android en USB, utiliser la redirection ADB et ces paramètres de lancement.

```powershell
adb reverse tcp:8000 tcp:8000
flutter run --dart-define=API_URL=http://127.0.0.1:8000
```

Le mode local utilise un compte partagé. Ne saisir que des données fictives. Le thème clair est activé au départ. Dans Profil, activer Mode sombre pour retrouver le fond #0A0D14 du kit. Les trois photographies de découverte proviennent des SVG On Boarding 5, 6 et 4 du kit fourni. Vérifier les droits de diffusion avant une publication commerciale.

## Parcours et écarts avec les 43 états SVG

| Famille | Adaptation |
|---|---|
| Démarrage et découverte | Logo Mpepo, trois pages photographiques, accès de démonstration ou connexion Firebase par e-mail. Pas de connexion sociale ni biométrique. |
| Accueil | Aller simple, aller-retour, sélection et permutation des villes, calendrier, classe, adultes et recherches récentes en session. Multiville propose des recherches séparées. |
| Résultats | Dates voisines, classe, horaire, tri par départ ou prix à devise unique. Préproduction avec escales et compagnie. Pas de filtre bagage ou CO₂ sans données fiables. |
| Dossier | Un nom et un prénom fictifs par adulte, grille des sièges indicative non transmise, extras facturés par le serveur. |
| Paiement | 15 minutes, M-Pesa, Orange Money, Airtel Money et carte simulés. Aucun moyen de paiement réel collecté. |
| Billets | À venir, à payer, passés, reprise, détail, annulation et export PDF de démonstration sans code d’embarquement. |
| Profil | Préférences, points simulés, invitation copiée sans prime. Galerie et caméra en aperçu local, sans OCR ni synchronisation. |
| Assistance | Réponses locales par rubrique, sans transfert vers un conseiller. |

## Options indépendantes

- TRAVELPORT_PP=true choisit la recherche de préproduction, sans passage à la caisse. Le serveur conserve les identifiants.
- FIREBASE_AUTH=true requiert une application Firebase native configurée sur chaque plateforme, le fournisseur e-mail activé, une API HTTPS avec MPEPO_STORE=firebase et le même projet. Utiliser FlutterFire pour configurer le projet natif après bootstrap. Aucun secret de service dans Flutter.
- La génération native initiale ajoute les permissions iOS pour les photos et la caméra. Configurer les signatures et les versions de plateforme avant distribution.

## Contrôle visuel

Sous PowerShell, définir $env:MPEPO_PREVIEWS="1" puis lancer flutter test. Les tests écrivent les rendus Flutter clair et sombre dans build/previews. Le workflow GitHub Actions les collecte sous mpepo-flutter. Les polices de test peuvent différer de celles d’un appareil.
