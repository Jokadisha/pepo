part of '../../main.dart';

class Help extends StatefulWidget {
  const Help({super.key});
  @override
  State<Help> createState() => _HelpState();
}

class _HelpState extends State<Help> {
  static const topics = {
    'Rechercher un vol':
        'Choisissez vos aéroports, les dates et la classe. Touchez le nombre d’adultes pour le modifier avant la recherche.',
    'Ajouter des passagers':
        'Sélectionnez un vol puis renseignez chaque voyageur. Pour modifier le nombre de voyageurs, relancez la recherche.',
    'Réservation et PNR':
        'Après confirmation, ouvrez « Mes réservations » pour retrouver le dossier. En préproduction, aucun billet utilisable ni paiement.',
    'Annulation':
        'Ouvrez le dossier dans « Mes réservations » puis confirmez son annulation. En cas de doute, actualisez le dossier avant toute nouvelle demande.',
    'Notifications':
        'L’onglet Notifications présente les événements de réservation enregistrés par le serveur.',
  };
  static const support = String.fromEnvironment('SUPPORT_EMAIL');
  Future<void> contact() async {
    String subject = 'Réservation', message = '';
    final send = await sheet<bool>(
      context,
      'Contacter le support',
      Column(
        children: [
          DropdownButtonFormField<String>(
            initialValue: subject,
            items: [
              for (final topic in [
                'Réservation',
                'Paiement',
                'Annulation',
                'Compte',
              ])
                DropdownMenuItem(value: topic, child: Text(topic)),
            ],
            onChanged: (v) => subject = v!,
          ),
          const SizedBox(height: 12),
          TextField(
            maxLines: 4,
            maxLength: 800,
            decoration: const InputDecoration(
              hintText:
                  'Décrivez votre demande sans mot de passe ni numéro de carte.',
            ),
            onChanged: (v) => message = v.trim(),
          ),
          action(
            support.isEmpty ? 'Copier la demande' : 'Préparer l’e-mail',
            () => Navigator.pop(context, true),
          ),
        ],
      ),
    );
    if (!mounted || send != true) return;
    if (message.isEmpty) {
      note(context, 'Saisissez votre demande.');
      return;
    }
    if (support.isNotEmpty) {
      try {
        if (await launchUrl(
          Uri(
            scheme: 'mailto',
            path: support,
            query:
                'subject=${Uri.encodeComponent(subject)}&body=${Uri.encodeComponent(message)}',
          ),
        ))
          return;
      } catch (_) {}
    }
    if (!mounted) return;
    if (support.isNotEmpty) {
      note(context, 'Aucune application de messagerie disponible.');
      return;
    }
    await Clipboard.setData(ClipboardData(text: '$subject\n$message'));
    if (mounted) note(context, 'Demande copiée, aucun envoi.');
  }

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
    OutlinedButton.icon(
      onPressed: contact,
      icon: const Icon(Icons.mail_outline),
      label: Text(
        support.isEmpty ? 'Préparer une demande' : 'Contacter le support',
      ),
    ),
    title('Choisir une question'),
    if (!topics.keys.any((k) => k.toLowerCase().contains(query)))
      const Text('Aucune rubrique trouvée. Essayez un autre mot.'),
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
