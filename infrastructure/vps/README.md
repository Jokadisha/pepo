# Mpepo • recherche privée sur VPS Linux

Depuis la racine Git sous PowerShell, exécuter `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\infrastructure\vps\deploy.ps1` après lecture du script. Utiliser le compte SSH non root déjà configuré avec sudo et Docker. Pour un port spécial, utiliser un alias OpenSSH existant. Seuls le backend et le script d’installation issus de HEAD sont transférés.

L’installation initiale vérifie la mémoire et le disque disponibles. Elle s’arrête si le nom existe. Elle crée sa propre image et un réseau Docker dédié, sans port publié. Le build partage les ressources du VPS. Prévoir une période calme. Les cinq paramètres Travelport PP sont saisis sans écho sur le serveur, conservés dans /opt/mpepo-search-pp/travelport.json avec droits 600. Utiliser les secrets renouvelés. Aucune modification de Caddy, du DNS, du pare-feu ou des projets Docker existants. Authentification par SSH uniquement. Stockage de démo éphémère. Ce mode est réservé à un test individuel.

Le script vérifie la santé et lance une recherche FIH–FBM à J+30. Conserver le tunnel affiché ouvert. Si le serveur interdit le transfert SSH, ne pas changer sa politique ni publier de port. Dans un second terminal PowerShell connecté au TECNO par USB :

~~~powershell
Invoke-RestMethod http://127.0.0.1:18765/health
& C:\Android\Sdk\platform-tools\adb.exe -s 1583415624007758 reverse --no-rebind tcp:18765 tcp:18765
cd apps\mobile
flutter run -d 1583415624007758 --dart-define=TRAVELPORT_PP=true --dart-define=API_URL=http://127.0.0.1:18765
~~~

Le mode TEST PP permet de rechercher des vols. Les opérations de réservation et paiement sont bloquées. Après le test arrêter Flutter, fermer le tunnel avec Ctrl+C et retirer uniquement la redirection Mpepo avec `& C:\Android\Sdk\platform-tools\adb.exe -s 1583415624007758 reverse --remove tcp:18765`. Sur le VPS, arrêt par `sudo docker stop mpepo-search-pp`, reprise par `sudo docker start mpepo-search-pp`. Après redémarrage du VPS la reprise est manuelle. En cas d’échec, consulter `sudo docker logs --tail 30 mpepo-search-pp`. Ne jamais publier les secrets ni transmettre le fichier JSON.
