# Mpepo • Back office de préproduction

Application Next.js avec TypeScript strict et Tailwind. Le navigateur communique avec Next sur le même domaine.
Le relais serveur vérifie l’origine des écritures et transmet les requêtes à FastAPI sous /v1/admin.
Le backend mobile PP enregistre ces routes uniquement si les deux secrets du bureau sont configurés.
Les données du bureau partagent la table docs de la base SQLite PP et ses sauvegardes.

## Essai local Linux sur une base vierge

Utiliser Node 24, npm, Python 3.12 et un terminal privé. À la racine du dépôt dans un environnement de confiance :

```bash
python3 -m venv .venv
source .venv/bin/activate
python3 -m pip install -r backend/requirements.txt
(cd apps/backoffice && npm ci && npm run build)
bash infrastructure/backoffice/pilot.sh init
bash infrastructure/backoffice/pilot.sh
```

Ouvrir http://127.0.0.1:3141 depuis la même machine. Le mode dev reste local.
Le pilote utilise ~/.mpepo-office-local, sans copier de compte mobile ni injecter de données.
Les appels Travelport nécessitent la configuration PP du serveur. Ne pas utiliser de données bancaires.
Le test initial affiche une fois le mot de passe temporaire au terminal. Le changer et scanner le QR
avec une application TOTP. Ne jamais enregistrer le QR ou le mot de passe dans les logs.
Mot de passe temporaire individuel valable 24 heures, défi de 5 minutes, 6 essais par 5 minutes,
session de 8 heures invalidée par une nouvelle connexion ou une suspension.
Le changement initial devient définitif après validation du code, pour éviter un compte bloqué si l’enrôlement est interrompu.

## Activation sur le service mobile PP existant

Intervention manuelle de l’exploitant uniquement. Tester et sauvegarder avant modification.
Ne pas exposer le port Next en accès direct. Ne pas déployer le pilote de développement sur Internet.

1. Préparer dans le répertoire config privé du service mobile deux fichiers distincts en mode 600
   appartenant au compte du conteneur. Générer office.key avec Fernet.generate_key() et office.gate avec
   secrets.token_hex(32), sans écraser les fichiers existants. Sauvegarder séparément la clé TOTP dans un coffre.
2. Déployer la version revue de mobile_pp avec le script de mise à jour Mpepo existant dans une fenêtre sans réservation.
   Le serveur lit ces deux fichiers sous /run/config. Tester le mobile avant toute ouverture du bureau.
3. Initialiser le premier compte dans un terminal privé du conteneur mobile mis à jour, sans journalisation de sortie.

```bash
sudo docker exec -it mpepo-mobile-pp sh -c 'export MPEPO_STORE=local MPEPO_DB=/data/holds.db OFFICE_KEY="$(cat /run/config/office.key)"; read -p "E-mail Direction : " email; exec python -m app.features.administration.auth "$email"'
```

4. Compiler Next avec npm ci puis npm run build sur un constructeur dédié. Lancer npm run start -- --hostname 127.0.0.1 --port 3141
   derrière un point d’entrée HTTPS privé isolé. Fournir au serveur Next uniquement OFFICE_GATE (contenu office.gate),
   OFFICE_ORIGIN (origine HTTPS exacte du bureau sans slash), OFFICE_API (origine HTTPS de Mpepo avec port 18443)
   et NODE_EXTRA_CA_CERTS (chemin absolu de ca.pem public validé). Ne jamais fournir office.key à Next.
   Vérifier limite de corps 8 Kio, en-tête Content-Length et délai du proxy supérieur à 95 secondes.
5. Tester MFA, refus inter-rôles, suspension, déconnexion et continuité mobile. Pour revenir en arrière,
   retirer l’accès au bureau et restaurer la version précédente du service mobile. Préserver les clés et les données.

## Périmètre

- Direction accède aux dix rubriques. Opérations traite clients, réservations, billets et assistance.
  Finance rapproche les dossiers et simule les tarifs. Assistance traite les clients et tickets.
  Marketing publie les campagnes. Toutes voient les agrégats.
- Recherche PP, vérification tarifaire, réservation sans paiement, contrôle et annulation utilisent le fournisseur existant.
  Vérifier les opérations incertaines dans Travelport avant toute reprise.
- Billetterie et finance lisent les dossiers avec PNR. Les annotations internes ne déclenchent aucune opération bancaire.
  La Direction peut demander une émission PP avec une carte agréée configurée sur le serveur uniquement.
  Réémission et remboursement suivent un circuit interne avec séparation des rôles et justificatif externe.
  Les simulations utilisent le même taux fixe que le prix mobile. L’export CSV reprend les dossiers filtrés.
- Seuls les comptes vérifiés apparaissent. Recherche exacte par e-mail haché. La suspension invalide les sessions mobiles.
- La validation de publication affiche les cinq dernières campagnes par ordre de modification sur la prochaine ouverture
  de l’accueil Flutter mis à jour. Envoi push public facultatif après confirmation. Support interne uniquement.
- Configuration de la prise de réservations du personnel et journal des 100 derniers événements. Les indicateurs de
  configuration ne prouvent pas la disponibilité des fournisseurs. Pagination côté navigateur pour la préproduction.
- Avant usage élargi, prévoir assistance en cas de perte simultanée du second facteur et des codes,
  rotation des clés, rétention des sessions et journaux, pagination serveur et revue des droits.

## Prix et intégrations PP

Le montant fournisseur constaté est conservé séparément. Le supplément global de 5 % inclut marge et frais.
Calcul sur le total du dossier taxes comprises, arrondi commercial une seule fois à la précision de la devise.
Aucun supplément par tronçon ni montant fixe. Les anciens dossiers sans prix figé nécessitent un nouveau devis
avant émission administrative. Les billets historiques ne sont pas refacturés. Le tableau cumule les frais
théoriques des émissions PP par devise. Le fournisseur reçoit uniquement son propre tarif. Il manque un canal
d’encaissement commercial habilité pour les frais. Ne pas utiliser en production.

Les options serveur suivantes sont désactivées par défaut. Pour les activer après validation des habilitations,
utiliser des fichiers privés 600 hors Git dans le dossier config déjà monté en lecture seule, avec office.key et office.gate.
Dans integrations-pp.json définir uniquement les booléens ticketing et push selon les services autorisés.
Vérifier les fichiers avant déploiement, une configuration incomplète bloque le démarrage.

- ticketing requiert approved-test-cards.json, avec une entrée visa ou mastercard contenant les chaînes
  holder, expiry (MMAA) et number de la carte fournie par Travelport pour la sandbox uniquement. Aucune vraie carte,
  aucun CVV. Après une réponse incertaine, vérifier le dossier chez le fournisseur avant toute reprise.
- push requiert firebase-push-pp.json (identité technique Firebase du projet PP autorisée à envoyer des notifications).
  Pour Android, compiler avec MPEPO_FCM_APP_ID, MPEPO_FCM_PROJECT, MPEPO_FCM_SENDER et MPEPO_FCM_API_KEY
  en paramètres dart-define issus du projet client PP. Ne jamais embarquer l’identité serveur. Le profil permet
  l’abonnement public de l’appareil. Un seul envoi générique par campagne publiée. Aucun PNR ni contenu client.
- Codes MFA de secours à stocker hors ligne à l’activation. Après vérification du mot de passe, un code à usage unique
  permet un nouvel enrôlement et révoque les sessions existantes. Un nouveau jeu est délivré après confirmation.
  Une invitation expirée non activée peut être recréée avec la même adresse depuis Personnel.
- Supervision affiche des mesures locales et les états de configuration. Elle ne vérifie pas les droits du PCC.

### Fidélité USD en préproduction

Dans Finances, ouvrir un dossier émis en USD et valider une seule fois sa marge
nette en dollars. Les 5 % regroupent marge et frais et constituent un plafond.
Déduire frais de dossier, taxes, assurances, crédits et coûts directs. Une offre
déjà remisée est exclue. Cocher manuellement la basse saison selon le départ.
L’action conserve l’opérateur et les paramètres dans le dossier.

Le niveau dépend des marges validées dans les 12 mois précédant la validation,
heure de Kinshasa. Bronze sous 200 USD, Argent dès 200 (×1,5), Or dès 600 (×2).
Multiplier la marge par 10, appliquer le niveau, doubler en basse saison puis
arrondir au point le plus proche (demi vers le haut). Maximum 1 000 par dossier.
Si le coût facial des gains, bonus inclus, dépasse 15 % de la marge du mois
clos, le mois suivant utilise 8 points par dollar. Sinon retour à 10, y compris
si le ratio est indéfini. Cible 12–15 %. Les scénarios de consommation à
60/70/80 % sont des estimations à valider avant toute écriture comptable.

Une nouvelle inscription vérifiée par OTP rapporte 100 points et son éventuel
parrain reçoit 200 points. Aucun bonus rétroactif. Le solde expire 12 mois
calendaires après le dernier gain. Le client applique ses points antérieurs en
une fois sur un nouveau dossier USD réservé avant émission. Chaque point enlève
0,01 USD du montant client. Une annulation confirmée libère le crédit encore
valide. Le montant fournisseur Travelport PP reste inchangé. Aucun encaissement
réel. Seuls les dossiers aériens du backend mobile SQLite sont raccordés.
