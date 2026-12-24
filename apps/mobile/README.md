# Mpepo mobile

## Essayer la démonstration autonome

Sur Android ARM64, installer l’APK de test issu du job apk. Aucun service externe n’est nécessaire. Utiliser uniquement des identités et photos fictives. Les montants, les sièges, les points, les codes d’invitation et les reçus sont simulés. Aucun débit ni billet de transport.

Dans apps/mobile, avec Flutter 3.50 stable et un appareil Android disponible, exécuter dans PowerShell

```powershell
dart bootstrap.dart
flutter pub get
flutter analyze lib test
flutter test
flutter test --dart-define=MPEPO_OFFLINE=true
flutter run --dart-define=MPEPO_OFFLINE=true
```

Le lancement initial crée les dossiers natifs manquants. Le script configure les autorisations de caméra et de galerie iOS, la permission Internet Android et le pictogramme Android. Le thème clair est activé au départ. Profil permet d’activer le thème sombre.

## Parcours de recette

1. Passer les photos de présentation puis ouvrir la démo. Pour Kinshasa vers Lubumbashi, le premier vol coûte 145 USD par adulte en économie.
2. Essayer le trajet inverse, puis le mode multiville. La démo accepte de deux à cinq vols à des dates croissantes. Les offres fictives regroupent tous les tronçons sur le même créneau horaire. Un enfant coûte 75 % du tarif adulte et un bébé 10 %. Le total est arrondi au dollar. Neuf voyageurs au maximum avec un bébé par adulte.
3. Choisir un vol, renseigner des noms fictifs et un siège par voyageur hors nourrissons. Le siège est une préférence identique pour tout le trajet. Les extras sont facturés par adulte.
4. Choisir Payer plus tard et reprendre le dossier dans Billets, À payer, dans les quinze minutes. Simuler le paiement, exporter le PDF et vérifier les points. Annuler pour vérifier le remboursement simulé et le retrait des points.
5. Fermer puis rouvrir pour vérifier les dossiers. Profil permet de réinitialiser les données autonomes. Les documents fictifs sont stockés localement via flutter_secure_storage. Ils ne sont pas transmis à l’API. Le sélecteur de photos peut laisser des copies temporaires. Supprimer également les originaux et les caches si nécessaire.
6. Dans Aide, choisir une question ou préparer une demande. SUPPORT_EMAIL permet de configurer le destinataire de l’application de messagerie. L’utilisateur confirme lui-même l’envoi. Sans destinataire, le texte est copié.

## Modes connectés

[Installation du serveur](../../README.md) · [Travelport PP](../../backend/TRAVELPORT.md)

Sans MPEPO_OFFLINE, le frontend utilise FastAPI. Sur Android USB, exécuter adb reverse tcp:8000 tcp:8000 puis flutter run --dart-define=API_URL=http://127.0.0.1:8000. Le serveur local partage un compte. Les méthodes de recherche actuelles acceptent uniquement les adultes. En multiville, les recherches sont séparées. La préférence de siège reste sur l’écran de saisie. L’historique des dossiers, le paiement simulé, les notifications et les points dépendent du serveur.

TRAVELPORT_PP=true sélectionne la consultation GDS sans commande. FIREBASE_AUTH=true active la connexion Firebase et exige une API HTTPS, un projet natif configuré avec FlutterFire et le même projet Firebase côté serveur. GOOGLE_LOGIN=true et APPLE_LOGIN=true affichent les boutons associés si la configuration native et les fournisseurs Firebase sont prêts. Ne placer aucun secret fournisseur dans Flutter. Ces modes connectés désactivent le moteur autonome.

## Livraison

Le workflow GitHub Actions produit les images des tests Flutter et un APK debug pour les essais. Le mode production nécessite une signature de diffusion, une validation sur appareils physiques et les intégrations réelles de billetterie et paiement. Les trois photos proviennent des écrans On Boarding 5, 6 et 4 du kit fourni. Vérifier les droits de diffusion commerciale.
