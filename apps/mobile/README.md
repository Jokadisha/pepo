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

## Configuration SMTP et comptes

Au premier déploiement de cette version, saisir le serveur SMTP du domaine, le port 465 (TLS) ou 587 (STARTTLS), l’adresse expéditrice, le nom d’utilisateur et le mot de passe dans le terminal SSH. Le script teste la connexion authentifiée avant l’arrêt du conteneur existant. Les paramètres restent dans /opt/mpepo-mobile-pp/config/smtp.json sur le VPS. Pour les modifier, depuis la racine sous Windows, lancer

```powershell
scp .\backend\app\features\accounts\mailer.py mpepo-vps:mpepo-mailer.py
ssh -t mpepo-vps "python3 mpepo-mailer.py /opt/mpepo-mobile-pp/config --replace"
```

Le serveur relit cette configuration à chaque envoi. Le code opérateur reste réservé aux sondes techniques du serveur. L’inscription par e-mail est ouverte sur le service HTTPS. Les comptes vérifiés peuvent accéder aux recherches et réservations de préproduction. Ne pas utiliser ce service pour des billets de production.

Choisir un mot de passe de 8 à 16 caractères. Valider le code à six chiffres reçu par e-mail avant cinq minutes. Cinq essais sont possibles. Le renvoi après 60 secondes invalide le code précédent. Les comptes existants confirment leur adresse lors de leur prochaine connexion. Si l’ancien mot de passe dépasse 16 caractères, le champ de remplacement apparaît pendant la saisie. Le changement ne prend effet qu’après validation.

Après une première connexion, fermer puis relancer l’application pour utiliser le déverrouillage du téléphone. Toute personne capable de déverrouiller le téléphone peut alors ouvrir cette session. Sur un téléphone partagé, se déconnecter dans Profil. La déconnexion supprime le jeton local et le révoque côté serveur si la connexion est disponible. La session expire après 30 jours.

## Recette sur téléphone

Débrancher le câble USB et utiliser le réseau mobile. Vérifier que la liste des dossiers est accessible. Saisir deux aéroports ou leurs codes IATA et une date future. Le compteur permet de choisir un à neuf adultes avant la recherche. En multiville chaque trajet fait l’objet d’une recherche distincte.

Sélectionner une offre réservable. Saisir les noms de tous les voyageurs et un contact commun avec indicatif séparé. Utiliser exclusivement les données autorisées par Travelport pour la préproduction. Vérifier le tarif et les noms avant de confirmer. La confirmation peut créer un dossier chez Travelport. Aucun billet utilisable ni paiement.

Ouvrir Billets puis actualiser le dossier pour contrôler la référence. La cloche affiche les changements de statut enregistrés depuis la mise à jour. En cas de statut incertain, contrôler le dossier chez Travelport avant tout nouvel essai. Pour annuler, ouvrir la réservation, confirmer l’annulation puis vérifier son statut.

## Depuis le terminal web Hostinger

Pour une mise à jour sans ordinateur, utiliser une session interactive de nzila-admin dans le dépôt extrait sur le VPS. Lancer `bash infrastructure/vps/console-update.sh` puis renseigner les paramètres SMTP uniquement dans le terminal. Pour réafficher la configuration HTTPS sans redéployer, ajouter `--show`.

Installer Mpepo Test sur Android ARM64 et coller dans l’écran de configuration le bloc affiché par son propre terminal, de la ligne HTTPS à la fin du certificat public incluse. Les versions de test compilées sur GitHub utilisent une signature de développement temporaire et un identifiant distinct de l’application locale. Une nouvelle compilation peut nécessiter la désinstallation de Mpepo Test. Les données locales de cette variante seront alors perdues.
