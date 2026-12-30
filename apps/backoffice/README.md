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
  Aucune émission, réémission, annulation de billet, collecte de carte ou remboursement automatique.
  Les règles tarifaires restent des simulations. L’export CSV reprend les dossiers filtrés.
- Seuls les comptes vérifiés apparaissent. Recherche exacte par e-mail haché. La suspension invalide les sessions mobiles.
- La validation de publication affiche les cinq dernières campagnes par ordre de modification sur la prochaine ouverture
  de l’accueil Flutter mis à jour. Aucun envoi push ni crédit de points. Support interne uniquement.
- Configuration de la prise de réservations du personnel et journal des 100 derniers événements. Les indicateurs de
  configuration ne prouvent pas la disponibilité des fournisseurs. Pagination côté navigateur pour la préproduction.
- Avant usage élargi, prévoir procédure de récupération MFA et de renouvellement des invitations expirées,
  rotation des clés, rétention des sessions et journaux, pagination serveur et revue des droits.
