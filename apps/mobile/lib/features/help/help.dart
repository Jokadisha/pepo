part of '../../main.dart';

class Help extends StatefulWidget {
  const Help({super.key});
  @override
  State<Help> createState() => _HelpState();
}

class _HelpState extends State<Help> {
  static const topics = {
    'Rechercher un vol':
        'Choisissez deux villes, la date et la classe dans Accueil. Les offres TEST PP sont consultables uniquement.',
    'Paiement en attente':
        'Ouvrez Billets puis À payer. Vous avez 15 minutes après la création du dossier pour simuler le paiement.',
    'Annulation et remboursement':
        'Ouvrez le dossier depuis Billets et confirmez son annulation. Le remboursement est fictif.',
    'Justificatif':
        'Dans Billets, ouvrez un voyage payé et choisissez Partager le justificatif PDF.',
    'Mon compte':
        'En mode local, utilisez uniquement des informations fictives. Le compte est partagé sur le serveur de démonstration.',
  };
  String query = '';
  final history = <String>[];
  @override
  Widget build(BuildContext context) => page('Assistance', [
    TextField(
      decoration: const InputDecoration(
        prefixIcon: Icon(Icons.search),
        hintText: 'Rechercher une rubrique',
      ),
      onChanged: (v) => setState(() => query = v.toLowerCase()),
    ),
    title('Assistant automatique'),
    const Text('Réponses locales · aucun conseiller en ligne.'),
    for (final key in history) ...[
      Align(
        alignment: Alignment.centerRight,
        child: Chip(label: Text(key)),
      ),
      panel([Text(topics[key]!)]),
    ],
    title('Choisir une question'),
    for (final key in topics.keys.where((k) => k.toLowerCase().contains(query)))
      ListTile(
        title: Text(key),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => setState(() {
          history.remove(key);
          history.insert(0, key);
        }),
      ),
    if (history.isNotEmpty)
      TextButton(
        onPressed: () => setState(history.clear),
        child: const Text('Effacer la discussion'),
      ),
  ]);
}
