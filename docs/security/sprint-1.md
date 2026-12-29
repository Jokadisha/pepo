# Mpepo • Sprint 1 — Préproduction

Référence de départ 1667479. Opérations manuelles réservées au propriétaire du déploiement.
Ne jamais exécuter en root, transmettre une clé dans le chat ou versionner les secrets.
Ne modifier ni le pare-feu ni les services partagés. Effectuer les tests sur des données de test.

## Registre sans valeurs

| Actif | Responsable | Emplacement | Action |
|---|---|---|---|
| Identifiants OAuth et compte PP | Responsable Travelport | /opt/mpepo-search-pp/travelport.json | Renouvellement prioritaire et révocation fournisseur |
| SMTP | Administrateur messagerie | config/smtp.json du service mobile | Compte dédié, rotation en cas d’exposition |
| Clé TLS et jeton opérateur | Exploitant Mpepo | config/server.key et config/operator | Accès restreint, renouvellement planifié avant échéance |
| Sessions et réservations | Exploitant Mpepo | data/holds.db | Sauvegarde quotidienne et exercice de reprise |
| Clé Fernet | Responsable sauvegardes | ~/.mpepo-backup/key | Copie séparée dans un coffre hors VPS avant activation |
| Signature Android PP | Responsable publication | Coffre de signature hors dépôt | Sauvegarder, consigner l’empreinte publique et limiter les accès |

Les rôles sont proposés, à affecter. Le certificat public ca.pem peut être distribué.
Le processus mobile peut lire sa configuration montée en lecture seule. Cette séparation
ne remplace pas une isolation entre comptes Linux ni un coffre de secrets.

## Vérifier sans modifier le service

Depuis la racine de la branche, sur Ubuntu 24.04 avec Python 3.12 et python3-cryptography.
Si une dépendance manque, arrêter avant installation et planifier le changement sur le VPS partagé.

```bash
whoami
/usr/bin/python3 -c 'import sqlite3, cryptography; assert hasattr(sqlite3.Connection,"serialize")'
/usr/bin/python3 -m unittest discover -s infrastructure/backup -v
/usr/bin/python3 infrastructure/backup/mpepo.py audit
```

En cas d’échec, examiner le propriétaire et les droits du chemin signalé sans afficher le contenu.
Le contrôle refuse liens symboliques, fichiers multiliens et accès groupe ou autres.
Ne pas appliquer de modification récursive des permissions.

## Initialisation unique et exercice de restauration

```bash
umask 077
/usr/bin/python3 infrastructure/backup/mpepo.py init
```

La clé ne sera jamais remplacée automatiquement. La conserver dans un coffre distinct
par transfert sécurisé. Sans elle, les archives sont inutilisables. Ne pas la copier avec les archives.

```bash
/usr/bin/python3 infrastructure/backup/mpepo.py backup
```

Copier uniquement le chemin de l’archive affiché dans la saisie ci-dessous.

```bash
read -r -p "Chemin de l'archive : " archive
essai=$(mktemp -d) && /usr/bin/python3 infrastructure/backup/mpepo.py restore --archive "$archive" --target "$essai/controle.db"
```

Attendre OK restore. L’exercice vérifie l’authenticité, l’intégrité SQLite et les colonnes
de docs. Vérifier séparément les données métier hors ligne avant toute reprise.
Supprimer uniquement la copie de contrôle déchiffrée après vérification.

```bash
rm -- "${essai:?}/controle.db" && rmdir -- "$essai"
```

## Planification facultative après validation

```bash
loginctl show-user "$USER" -p Linger
systemctl --user status
```

Pour fonctionner après déconnexion, le gestionnaire utilisateur doit rester actif.
Si Linger=no ou si le bus utilisateur manque, différer l’activation et prévoir
une planification approuvée par l’administrateur. Ne pas changer les paramètres de Nzila.

```bash
install -Dm700 infrastructure/backup/mpepo.py "$HOME/.local/lib/mpepo/mpepo.py"
install -Dm600 -t "$HOME/.config/systemd/user" infrastructure/backup/mpepo-backup.{service,timer}
systemctl --user daemon-reload
systemctl --user enable --now mpepo-backup.timer
systemctl --user start mpepo-backup.service
systemctl --user list-timers mpepo-backup.timer
journalctl --user -u mpepo-backup.service -n 8 --no-pager
```

Sauvegarde à 02 h 30 UTC. Contrôler chaque jour le dernier succès et l’espace libre.
Pas de purge automatique. Exporter les archives hors VPS et valider la rétention avant usage durable.
Limite de 32 Mio pour la base préproduction, traitement en mémoire, aucune sauvegarde des secrets
ou pièces externes. Prévoir une solution de sauvegarde en flux avant cette limite.
Arrêt sans suppression des archives avec `systemctl --user disable --now mpepo-backup.timer`.

## Rotation Travelport PP

Obtenir les nouveaux identifiants auprès de Travelport. Si l’exposition est toujours active,
demander la révocation immédiate des anciens accès, même si une interruption PP en résulte.
Ne pas mélanger les secrets de production et de test. Vérifier le PCC existant.
Prévoir une fenêtre sans réservation après la sauvegarde et le contrôle SMTP.

```bash
python3 infrastructure/vps/refresh.py
```

Uniquement après validation OAuth et redémarrage réussi du service de recherche,
recréer le conteneur mobile pour relire le fichier remplacé par renommage atomique.

```bash
bash infrastructure/vps/mobile.sh 191.45.14.118 update
```

Contrôler la réponse travelport_pp, puis tester sur TECNO la connexion, un OTP sur une
adresse autorisée et une recherche sans réservation. Confirmer la révocation fournisseur.
En cas d’échec, vérifier les deux services, conserver la sauvegarde et ne jamais réactiver
les secrets exposés. Le retour du conteneur précédent ne restaure pas les identifiants.

## Android et CI

Sur un environnement Linux de compilation isolé et approuvé, avec Flutter stable, JDK,
SDK Android et apksigner dans PATH, utiliser une copie neuve sans android/ généré.
Injecter depuis le coffre MPEPO_STORE (chemin absolu du keystore PP), MPEPO_ALIAS,
MPEPO_STORE_PASSWORD, MPEPO_KEY_PASSWORD et MPEPO_CERT_SHA256 (64 hex minuscules
sans séparateurs, empreinte de référence indépendante). Ne jamais utiliser la clé de production.
Exécuter `bash infrastructure/android/release.sh` à la racine. Conserver en privé
build/symbols avec le numéro de version. Ne distribuer que si le contrôle de signature réussit.
L’identifiant tech.mpepo.mpepo.pp est distinct du debug. Le mode portable nécessite
la configuration HTTPS publique de confiance lors du premier lancement. Ne pas désinstaller
l’ancienne APK avant les essais. Le workflow existant génère toujours le debug de test.

Le contrôle Git repère certains noms et en-têtes de clés dans les petits fichiers suivis.
Il ne couvre ni tout l’historique ni les secrets arbitraires. Activer aussi les protections GitHub
de branches et de détection des secrets. Valider la CI, la compilation signée, le test
sur appareil et la copie hors site avant de clôturer le sprint.
