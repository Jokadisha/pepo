part of '../../main.dart';

class Inbox extends StatelessWidget {
  const Inbox({super.key});
  @override
  Widget build(BuildContext context) => const PpHistory(inbox: true);
}

Widget historyContent(
  BuildContext context,
  List rows,
  bool inbox,
  VoidCallback reload,
) {
  final items = <Json>[
    for (final row in rows)
      if (inbox)
        for (final event in row['events'] ?? [])
          {'row': row, 'at': event['at'], 'status': event['status']}
      else
        {
          'row': row,
          'at': (row['events'] as List?)?.lastOrNull?['at'] ?? '',
          'status': row['status'],
        },
  ]..sort((a, b) => b['at'].compareTo(a['at']));
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (items.isEmpty) ...[
        const SizedBox(height: 72),
        Icon(
          inbox ? Icons.notifications_none : Icons.confirmation_number_outlined,
          size: 52,
          color: mpepoOrange,
        ),
        Center(
          child: title(inbox ? 'Aucune notification' : 'Aucune réservation'),
        ),
      ],
      for (final item in items)
        Builder(
          builder: (ctx) {
            final row = item['row'] as Json;
            final flights = row['outbound'] as List? ?? [];
            final at = DateTime.tryParse(item['at'])?.toLocal();
            return Card(
              child: InkWell(
                onTap: () async {
                  await go(ctx, PpRecord(row));
                  if (ctx.mounted) reload();
                },
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (flights.isNotEmpty)
                        FlightLine(flights.cast<Json>(), full: !inbox),
                      Text(_status(item['status'])),
                      if (row['locator'] != null)
                        Text('PNR · ${row["locator"]}'),
                      if (inbox && at != null)
                        Text(
                          '${dateText(iso(at))} · ${at.toString().substring(11, 16)}',
                        ),
                      if (!inbox && row['total'] != null)
                        Text(
                          '${row["adults"]} adulte(s) · ${row["total"]} ${row["currency"]}',
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      TextButton.icon(
        icon: const Icon(Icons.refresh),
        label: const Text('Actualiser'),
        onPressed: reload,
      ),
    ],
  );
}
