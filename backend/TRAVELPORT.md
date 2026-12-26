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

Les montants de préproduction ne sont pas commercialisables. Aucun paiement commercial. Les routes /v1/bookings et de paiement restent simulées. Les offres PP ne doivent pas y être transmises.

## Visa et Mastercard • émission GDS en sandbox

Le parcours ci-dessous utilise exclusivement Air v11 PP et des voyageurs fictifs. Ne jamais utiliser une carte réelle. Les scénarios automatisés utilisent un transport HTTP simulé. Avant tout essai fournisseur, confirmer les habilitations du PCC et les cartes autorisées avec Travelport. Pour la production, prévoir une collecte conforme aux exigences du prestataire et une revue PCI DSS. Aucun PAN ou CVV ne doit être transmis par le client Mpepo.

1. Configurer l’opérateur Firebase décrit plus haut. Injecter côté serveur les secrets éphémères TRAVELPORT_TEST_VISA_NUMBER, TRAVELPORT_TEST_VISA_HOLDER et TRAVELPORT_TEST_VISA_EXPIRY (MMYY). Pour Mastercard, remplacer VISA par MASTERCARD. Les tests ciblent les cartes à 16 chiffres. Ne pas utiliser de valeurs réelles. Le CVV est exclu du parcours GDS.
2. Activer TRAVELPORT_TEST_TICKETING=1 uniquement pour le test. Utiliser un dossier créé par /holds, encore au statut held. Le service traite une seule offre GDS en GBP, USD, EUR ou CDF. La prise en charge effective dépend de la compagnie et du compte.
3. Envoyer POST /v1/flights/travelport/holds/{quote_id}/card avec le jeton Firebase de l’opérateur. Exemple de corps à adapter au montant exact du devis.

```json
{"request_id":"b101786a-5bf4-451b-90c9-248f403bd895","brand":"visa","expected_total":"375.20","currency":"GBP"}
```

La marque accepte visa ou mastercard. Générer un UUID par demande et le conserver pour les répétitions. Le serveur contrôle la devise et le total du dossier, ouvre une session après réservation, ajoute la carte de test et applique le paiement. Après validation de la session, il relit le dossier. Seul ticketed_pp confirme que le système a retrouvé les billets de test. Aucun règlement bancaire réel ne peut être déduit de ce statut.

Consulter GET /v1/flights/travelport/holds/{quote_id}. En cas de payment_pending ou ticket_pending persistant ou de manual_review, suspendre toute reprise et rapprocher le dossier dans Travelport. Les autres opérations sur le dossier sont bloquées. Ne pas utiliser DELETE pour annuler un billet émis. Retirer les secrets et désactiver le commutateur après les essais.

[Form of Payment](https://support.travelport.com/webhelp/jsonapis/airv11/Content/Air11/Ticketing/APIRef_AddFOP.htm) · [Payment](https://support.travelport.com/webhelp/jsonapis/airv11/Content/Air11/Ticketing/APIRef_AddPayment.htm)
