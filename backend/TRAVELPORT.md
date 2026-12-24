# Travelport Air v11 • préproduction

Depuis backend sous Windows, utiliser Python 3.12.

```powershell
py -3.12 -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
.\.venv\Scripts\python.exe -m pytest -q
.\.venv\Scripts\python.exe run_travelport.py --smoke
```

Le lanceur demande en saisie masquée TRAVELPORT_CLIENT_ID, TRAVELPORT_CLIENT_SECRET, TRAVELPORT_USERNAME, TRAVELPORT_PASSWORD et TRAVELPORT_PCC (XXXX-1G ou XXXX_1G). Un TRAVELPORT_ACCESS_GROUP injecté dans le processus remplace le PCC. Garder ces valeurs dans un gestionnaire de secrets côté serveur. Désactiver les journaux de requêtes HTTP détaillés, y compris chez le proxy.

Le test utilise les hôtes auth.pp.travelport.net et api.pp.travelport.net avec vérification TLS. Un adulte en Economy, départ à J+30, retour éventuel à J+37. FIH–NBO simple puis aller-retour et FIH–FBM simple. Chaque session temporaire est supprimée après comparaison du prix. Aucun engagement de réservation. En cas de fermeture incertaine, vérifier la session auprès de Travelport.

## API

Pour démarrer sur la boucle locale, exécuter la même commande sans --smoke. Consulter http://127.0.0.1:8000/docs. Le mode local représente une seule identité partagée et ne doit jamais être exposé. Utiliser Firebase en environnement partagé. Un seul processus pour les références temporaires en mémoire. Limite de 30 appels Air par minute par processus, suppression toujours permise. Un redémarrage invalide les références.

Toutes les routes suivantes sont relatives à /v1/flights/travelport.

- POST /search avec origin, destination, departure (AAAA-MM-JJ), inbound facultatif, adults et cabin. Les références offer_id restent valides au maximum cinq minutes.
- POST /price avec offer_id. Confirmer le total et la devise affichés, surtout si changed vaut true. Le quote_id appartient à l’utilisateur et expire après trois minutes.
- POST /check avec quote_id si TRAVELPORT_CHECK=1. Consomme le devis, ajoute des voyageurs fictifs et l’offre puis relit le prix et détruit la session. Un écart de tarif renvoie HTTP 409.
- POST /holds avec un nouveau quote_id pour engager un dossier GDS de test avec des voyageurs fictifs. Réservé au seul UID Firebase défini par TRAVELPORT_OPERATOR_UID, hors émulateurs. Laisser cette variable absente par défaut. GET /holds/{quote_id} relit le dossier actif. DELETE /holds/{quote_id} contrôle le dossier et demande son annulation. Ces trois opérations ont uniquement été testées sur réponses simulées. Vérifier les droits de l’agence et utiliser un environnement isolé avant activation.
- Un même devis ne doit pas déclencher deux engagements. Si le statut reste commit_pending, cancel_pending ou manual_review, vérifier le dossier chez Travelport avant toute autre action. Le document privé conserve la session pour rapprochement. Ne pas relancer avec un nouveau devis sans contrôle.

Les montants de préproduction ne sont pas commercialisables. Aucun débit ni billet. Les routes /v1/bookings et de paiement restent simulées. Les offres PP ne doivent pas y être transmises.
