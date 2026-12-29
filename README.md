# Mpepo

Application Flutter et API Python pour la recherche et la réservation en préproduction Travelport. La version privée utilise le service HTTPS dédié, son certificat et des comptes vérifiés par e-mail. Les résultats, prix et références proviennent du fournisseur. Aucune émission ni facturation dans ce parcours.

- [Installer et vérifier l’application mobile](apps/mobile/README.md)
- [Infrastructure VPS](infrastructure/vps)
- [Code des opérations Travelport](backend/app/features/flights)

Les anciens parcours avec génération de prix, points et paiements locaux sont réservés aux tests automatisés. Les données du service privé restent dans le volume du serveur Mpepo. Les réservations sont isolées par compte après validation de l’adresse e-mail.
