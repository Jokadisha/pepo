part of '../../main.dart';

String statusName(String status) =>
    const {
      'simulation': 'À payer',
      'created': 'Dossier créé',
      'confirmed_demo': 'Payé · démo',
      'expired': 'Expiré',
      'cancelled': 'Annulé',
    }[status] ??
    status;

class Remote extends StatefulWidget {
  final String path;
  final Widget Function(Json, VoidCallback) builder;
  const Remote(this.path, this.builder, {super.key});
  @override
  State<Remote> createState() => _RemoteState();
}

class _RemoteState extends State<Remote> {
  late Future<dynamic> request = load();
  Future<Json> load() async {
    final data = await Api.call(widget.path) as Json;
    if (!widget.path.startsWith('bookings?') &&
        !widget.path.startsWith('me/notifications?'))
      return data;
    final cursors = <String>{};
    while (data['next'] != null && mounted) {
      final cursor = data['next'] as String;
      if (!cursors.add(cursor)) throw StateError('Pagination incorrecte');
      final next = await Api.call(
        '${widget.path}&after=${Uri.encodeQueryComponent(cursor)}',
      );
      (data['items'] as List).addAll(next['items']);
      data['next'] = next['next'];
    }
    return data;
  }

  void refresh() {
    if (mounted)
      setState(() {
        request = load();
      });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<dynamic>(
    future: request,
    builder: (_, s) {
      if (s.connectionState != ConnectionState.done)
        return const Center(child: CircularProgressIndicator());
      if (s.hasError) return retry(s.error, refresh);
      return widget.builder(s.data as Json, refresh);
    },
  );
}

class Tickets extends StatefulWidget {
  const Tickets({super.key});
  @override
  State<Tickets> createState() => _TicketsState();
}

class _TicketsState extends State<Tickets> {
  int filter = 0;
  String query = '';
  int revision = 0;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Mes billets'),
      actions: [
        IconButton(
          onPressed: () => setState(() {
            revision++;
          }),
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: Remote('bookings?limit=50', key: ValueKey(revision), (data, refresh) {
      final rows =
          (data['items'] as List).cast<Json>().where((b) {
            final trip = b['trip'] as Json;
            if (!'${b["reference"]} ${routeName(trip)} ${cities[trip["origin"]]} ${cities[trip["destination"]]}'
                .toLowerCase()
                .contains(query))
              return false;
            final past =
                ['expired', 'cancelled'].contains(b['status']) ||
                (b['trip']['inbound'] ??
                            b['trip']['legs']?.last['departure'] ??
                            b['trip']['departure'])
                        .toString()
                        .compareTo(iso(DateTime.now())) <
                    0;
            return filter == 2
                ? past
                : !past &&
                      (filter == 0
                          ? b['status'] == 'confirmed_demo'
                          : b['status'] == 'simulation');
          }).toList()..sort(
            (a, b) => a['trip']['departure'].toString().compareTo(
              b['trip']['departure'],
            ),
          );
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Ville, aéroport ou référence',
            ),
            onChanged: (v) => setState(() => query = v.trim().toLowerCase()),
          ),
          const SizedBox(height: 12),
          SegmentedButton<int>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 0, label: Text('À venir')),
              ButtonSegment(value: 1, label: Text('À payer')),
              ButtonSegment(value: 2, label: Text('Passés')),
            ],
            selected: {filter},
            onSelectionChanged: (s) => setState(() => filter = s.first),
          ),
          if (rows.isEmpty) title('Aucun dossier dans cette rubrique.'),
          for (final b in rows)
            InkWell(
              onTap: () async {
                await go(context, Ticket(b['id']));
                refresh();
              },
              child: panel([
                Text('${statusName(b["status"])} · ${b["reference"]}'),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    title(b['trip']['origin']),
                    const Icon(Icons.flight_takeoff, color: purple),
                    title(b['trip']['destination']),
                  ],
                ),
                Text(detail(b['trip'])),
                const Divider(),
                Text('${b["offer"]["outbound"]} · ${b["total"]} USD'),
              ]),
            ),
        ],
      );
    }),
  );
}

class Ticket extends StatelessWidget {
  final String id;
  const Ticket(this.id, {super.key});
  Future<void> export(Json b) async {
    final doc = pw.Document();
    doc.addPage(
      pw.Page(
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              'MPEPO   /   SIMULATION',
              style: pw.TextStyle(fontSize: 24),
            ),
            pw.Text('Sans valeur de transport - Aucun billet emis'),
            pw.SizedBox(height: 32),
            pw.Text(b['reference']),
            for (final leg in b['trip']['legs'] ?? [b['trip']])
              pw.Text(
                '${leg["origin"]} - ${leg["destination"]}   ${leg["departure"]}  ${b["offer"]["outbound"]}',
              ),
            if (b['trip']['inbound'] != null)
              pw.Text(
                'Retour ${b["trip"]["inbound"]}  ${b["offer"]["returning"]}',
              ),
            pw.Text(
              'Total ${b["total"]} USD - ${countPeople(b["trip"])} passager(s)',
            ),
          ],
        ),
      ),
    );
    await Printing.sharePdf(
      bytes: await doc.save(),
      filename: '${b["reference"]}.pdf',
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Détail du voyage')),
    body: Remote(
      'bookings/$id',
      (b, refresh) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          panel([
            Text('${b["reference"]} · ${statusName(b["status"])}'),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(child: title(b['trip']['origin'])),
                const Expanded(child: Divider()),
                const Icon(Icons.flight, color: purple),
                const Expanded(child: Divider()),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: title(b['trip']['destination']),
                  ),
                ),
              ],
            ),
            Text(detail(b['trip'])),
            ...itinerary(b['trip'], b['offer']),
            const Divider(),
            for (final p in b['passengers'])
              Text(
                '${p["given_name"]} ${p["family_name"]}${p["seat"] == null ? "" : " · Siège " + p["seat"]}',
              ),
            const Divider(),
            for (final fee in (b['fees'] as Json).entries)
              Text(
                '${const {"lounge": "Salon VIP", "extra_bag": "Bagage supplémentaire", "assistance": "Accompagnement"}[fee.key] ?? fee.key} · ${fee.value} USD',
              ),
            title('Total · ${b["total"]} USD'),
            if (b['payment']?['status'] == 'refunded_demo')
              const Text('Remboursement simulé'),
            const Text('Simulation sans valeur de transport.'),
          ]),
          if (b['status'] == 'simulation' &&
              (b['passengers'] as List).isNotEmpty)
            action('Reprendre le paiement', () async {
              await go(context, Payment(b));
              refresh();
            }),
          if (b['status'] == 'simulation' && (b['passengers'] as List).isEmpty)
            action('Compléter le dossier', () async {
              await go(context, Checkout(b['trip'], b['offer'], resume: b));
              refresh();
            }),
          if (b['status'] == 'confirmed_demo')
            action('Partager le justificatif PDF', () async {
              try {
                await export(b);
              } catch (_) {
                if (context.mounted) note(context, 'Export indisponible.');
              }
            }),
          if (['simulation', 'confirmed_demo'].contains(b['status']))
            TextButton(
              onPressed: () async {
                final ok = await sheet<bool>(
                  context,
                  'Annuler ce dossier ?',
                  action(
                    'Confirmer l’annulation',
                    () => Navigator.pop(context, true),
                  ),
                );
                if (ok == true) {
                  try {
                    await Api.call('bookings/$id/cancel', {});
                    refresh();
                  } catch (e) {
                    if (context.mounted) note(context, errorText(e));
                  }
                }
              },
              child: const Text('Annuler le voyage'),
            ),
        ],
      ),
    ),
  );
}

class Inbox extends StatelessWidget {
  const Inbox({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Notifications')),
    body: Remote(
      'me/notifications?limit=50',
      (data, refresh) => ListView(
        children: [
          if ((data['items'] as List).isEmpty)
            const ListTile(title: Text('Aucune notification')),
          for (final item in data['items'])
            ListTile(
              leading: const Icon(Icons.notifications_outlined),
              title: Text(statusName(item['type'])),
              subtitle: Text(item['reference']),
              onTap: () async {
                await go(context, Ticket(item['booking_id']));
                refresh();
              },
            ),
        ],
      ),
    ),
  );
}

class Transactions extends StatelessWidget {
  const Transactions({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Transactions simulées')),
    body: Remote('bookings?limit=50', (data, refresh) {
      final paid = (data['items'] as List)
          .cast<Json>()
          .where((b) => b['payment'] != null)
          .toList();
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (paid.isEmpty) title('Aucune transaction.'),
          for (final b in paid)
            Card(
              child: ListTile(
                title: Text(b['reference']),
                subtitle: Text(
                  b['payment']['status'] == 'refunded_demo'
                      ? 'Remboursé'
                      : 'Payé',
                ),
                trailing: Text('${b["total"]} USD'),
                onTap: () async {
                  await go(context, Ticket(b['id']));
                  refresh();
                },
              ),
            ),
        ],
      );
    }),
  );
}
