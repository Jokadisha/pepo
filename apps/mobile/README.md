# Mpepo mobile

## Mise à jour du service privé existant

Depuis la racine du dépôt sous Windows, avec le profil SSH mpepo-vps, attendre la fin de toute réservation en cours puis lancer

```powershell
git switch feature/travelport-sandbox
git pull --ff-only
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\infrastructure\vps\mobile.ps1 -Update -DebugApk
adb install -r .\apps\mobile\build\app\outputs\flutter-apk\app-debug.apk
```

La mise à jour interrompt brièvement le conteneur mobile, conserve le réseau, les volumes et le certificat puis vérifie les capacités via HTTPS. Le script tente de redémarrer la version précédente si la vérification échoue. Pour reconstruire uniquement le client, remplacer -Update par -BuildOnly. Garder le code opérateur confidentiel.

## Recette sur téléphone

Débrancher le câble USB et utiliser le réseau mobile. Vérifier que la liste des dossiers est accessible. Saisir deux aéroports ou leurs codes IATA et une date future. Le compteur permet de choisir un à neuf adultes avant la recherche. En multiville chaque trajet fait l’objet d’une recherche distincte.

Sélectionner une offre réservable. Saisir les noms de tous les voyageurs et un contact commun avec indicatif séparé. Utiliser exclusivement les données autorisées par Travelport pour la préproduction. Vérifier le tarif et les noms avant de confirmer. La confirmation peut créer un dossier chez Travelport. Aucun billet utilisable ni paiement.

Ouvrir Billets puis actualiser le dossier pour contrôler la référence. La cloche affiche les changements de statut enregistrés depuis la mise à jour. En cas de statut incertain, contrôler le dossier chez Travelport avant tout nouvel essai. Pour annuler, ouvrir la réservation, confirmer l’annulation puis vérifier son statut.
