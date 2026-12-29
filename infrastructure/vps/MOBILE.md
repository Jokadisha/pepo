# Mpepo sur Android • test autonome privé

Ce mode cible un seul opérateur et une seule IPv4 stable. Le serveur autorise la recherche Travelport PP, AirPrice, la création d’un dossier avec des adultes fictifs, sa consultation et son annulation. Ni paiement ni émission de billet. Le PNR de six caractères provient du locator 1G de la réponse Travelport. Une réponse incertaine doit être rapprochée chez Travelport avant de recommencer. Ne jamais utiliser de données de vrais voyageurs.

## Installation initiale

Depuis la racine du dépôt dans PowerShell, vérifier le profil SSH mpepo-vps avec ssh -G mpepo-vps. Seul le profil déjà autorisé doit être utilisé. Un compte non root avec sudo, le déploiement de recherche privé et un VPS Ubuntu équipé de Docker, OpenSSL et systemd-socket-proxyd sont nécessaires. Le script ajoute un conteneur, un réseau et deux unités systemd distincts. Le service écoute sur toutes les interfaces IPv4 du VPS au port 18443. Il ne modifie ni Caddy ni SSH ni les règles du pare-feu. Le port devient joignable depuis Internet si le réseau le permet. Le service impose TLS et un secret de 128 bits. Toute personne qui dispose du secret peut gérer les mêmes dossiers.

~~~powershell
git pull --ff-only
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\infrastructure\vps\mobile.ps1
~~~

Vérifier l’adresse affichée avant de saisir MPEPO. Le script teste le certificat et la santé localement sur le serveur, puis récupère uniquement le certificat public par SSH et construit l’APK de test avec la clé Android de développement locale. Si seule la compilation échoue, ajouter -BuildOnly à la commande PowerShell. Pour contrôler l’accès depuis Windows avant de débrancher le téléphone :

~~~powershell
$ip = (ssh -G mpepo-vps | Select-String '^hostname ' | Select-Object -First 1).Line.Split(' ')[1]
Test-NetConnection $ip -Port 18443
~~~

En cas de blocage vérifier le pare-feu Hostinger et UFW. N’autoriser que TCP 18443 et limiter la source à l’adresse de sortie du téléphone si stable. Aucun besoin d’ouvrir 8000, de couper UFW ou de modifier les règles Nzila.

~~~powershell
& "C:\Android\Sdk\platform-tools\adb.exe" -s 1583415624007758 install -r .\apps\mobile\build\app\outputs\flutter-apk\app-release.apk
ssh mpepo-vps "cat /opt/mpepo-mobile-pp/config/operator"
~~~

Afficher ce code en privé, le saisir sur le téléphone et fermer le terminal. Ne pas partager de capture ni ajouter ce code à Git. Le téléphone conserve le code dans le stockage sécurisé. Débrancher le téléphone et tester en 4G. L’ancienne application de démonstration utilise le même identifiant Android. En cas de conflit de signature, ne pas la désinstaller sans avoir vérifié les données locales à conserver.

## Exploitation

Les dossiers sont conservés dans /opt/mpepo-mobile-pp/data/holds.db sur le VPS. Protéger ce dossier et ses sauvegardes. Les références de recherche et de devis expirent en mémoire. Après une coupure, consulter Dossiers avant de tenter une autre réservation. Le mode de test ne synchronise pas les dossiers dans Firebase. Si le compte Travelport change via refresh.py, redémarrer aussi le conteneur mobile pour relire les identifiants.

Commandes Ubuntu pour retirer l’accès d’un téléphone perdu et afficher un nouveau code uniquement en privé :

~~~bash
(umask 077 && openssl rand -hex 16 > /opt/mpepo-mobile-pp/config/operator.new && mv /opt/mpepo-mobile-pp/config/operator.new /opt/mpepo-mobile-pp/config/operator)
sudo docker restart mpepo-mobile-pp
cat /opt/mpepo-mobile-pp/config/operator
~~~

Pour fermer l’accès et conserver les données :

~~~bash
sudo systemctl disable --now mpepo-mobile-pp.socket
sudo systemctl stop mpepo-mobile-pp.service
sudo docker stop mpepo-mobile-pp
~~~

Le certificat est limité à l’IP et expire après 365 jours. Sa clé de CA est supprimée après signature. Prévoir un renouvellement du certificat et une nouvelle compilation avant expiration ou en cas de changement d’IP. Ne jamais désactiver la validation TLS. Ce déploiement de test n’est pas destiné à la distribution publique.
