part of '../../main.dart';

class Results extends StatefulWidget {
  final Json trip;
  const Results(this.trip, {super.key});
  @override
  State<Results> createState() => _ResultsState();
}

class _ResultsState extends State<Results> {
  late Json trip = {...widget.trip};
  late Future<dynamic> request = fetch();
  bool direct = false;
  RangeValues hours = const RangeValues(0, 24);
  String sort = 'Départ', carrier = 'Toutes';
  Future<dynamic> fetch() => Api.call('flights/travelport/search', trip);
  void reload() => setState(() {
    request = fetch();
    sort = 'Départ';
    carrier = 'Toutes';
  });
  List<Json> segments(Json o, String leg) => (o[leg] as List).cast<Json>();
  String departure(Json o) =>
      segments(o, 'outbound').first['depart'].toString().split('T').last;
  String airline(Json o) =>
      segments(o, 'outbound').first['flight'].toString().substring(0, 2);
  void filters(List<Json> rows) {
    sheet<void>(
      context,
      'Filtrer les vols',
      StatefulBuilder(
        builder: (ctx, update) => Column(
          children: [
            ...[
              SwitchListTile(
                title: const Text('Sans escale'),
                value: direct,
                onChanged: (v) => update(() => direct = v),
              ),
              Wrap(
                spacing: 6,
                children: [
                  for (final a in {'Toutes', ...rows.map(airline)})
                    ChoiceChip(
                      label: Text(a),
                      selected: carrier == a,
                      onSelected: (_) => update(() => carrier = a),
                    ),
                ],
              ),
            ],
            Text(
              'Départ entre ${hours.start.round()} h et ${hours.end.round()} h',
            ),
            RangeSlider(
              values: hours,
              max: 24,
              divisions: 24,
              onChanged: (v) => update(() => hours = v),
            ),
            TextButton(
              onPressed: () => update(() {
                hours = const RangeValues(0, 24);
                direct = false;
                carrier = 'Toutes';
              }),
              child: const Text('Réinitialiser'),
            ),
            action('Afficher les vols', () => Navigator.pop(ctx)),
          ],
        ),
      ),
    ).then((_) {
      if (mounted) setState(() {});
    });
  }

  void select(Json offer) {
    go<bool>(
      context,
      Scaffold(
        appBar: AppBar(title: const Text('Détails du vol')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(22),
            children: [
              panel([
                for (final leg in ['outbound', 'inbound'])
                  for (final segment in segments(offer, leg))
                    FlightLine([segment], full: true),
                Text(detail(trip)),
                if (offer['mpepo_fee'] != null)
                  Text(
                    'Frais Mpepo inclus (5 %) · ${offer["mpepo_fee"]} ${offer["currency"]}',
                  ),
                const Divider(height: 30),
                Center(
                  child: Text(
                    'Total   ${offer["total"]} ${offer["currency"]}',
                    style: const TextStyle(
                      fontSize: 23,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ]),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Annuler'),
                    ),
                  ),
                  if (Api.autonomous && offer['offer_id'] != null) ...[
                    const SizedBox(width: 16),
                    Expanded(
                      child: action(
                        'Confirmer',
                        () => Navigator.pop(context, true),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 14),
              Text(
                Api.autonomous && offer['offer_id'] != null
                    ? 'Le prix sera vérifié après la saisie des voyageurs.'
                    : 'Offre de préproduction en consultation uniquement.',
              ),
            ],
          ),
        ),
      ),
    ).then((ok) {
      if (!mounted || ok != true) return;
      go(context, Checkout(trip, offer));
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Résultats de recherche')),
    body: FutureBuilder<dynamic>(
      future: request,
      builder: (c, s) {
        if (s.connectionState != ConnectionState.done)
          return const Center(child: CircularProgressIndicator());
        if (s.hasError) return retry(s.error, reload);
        final rows = (s.data as List).cast<Json>();
        final visible =
            rows.where((o) {
              final hour = int.parse(departure(o).split(':').first);
              return hour >= hours.start &&
                  hour < hours.end &&
                  (carrier == 'Toutes' || airline(o) == carrier) &&
                  (!direct ||
                      [
                        'outbound',
                        'inbound',
                      ].every((key) => segments(o, key).length <= 1));
            }).toList()..sort(
              (a, b) => sort == 'Prix'
                  ? num.parse(
                      a['total'].toString(),
                    ).compareTo(num.parse(b['total'].toString()))
                  : departure(a).compareTo(departure(b)),
            );
        return ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Text(detail(trip)),
            if (trip['legs'] != null)
              for (final leg in trip['legs'])
                Text('${routeName(leg)} · ${dateText(leg["departure"])}'),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              children: [
                if (trip['legs'] == null)
                  for (final i in [-1, 0, 1])
                    Builder(
                      builder: (c) {
                        final d = DateTime.parse(
                          trip['departure'],
                        ).add(Duration(days: i));
                        final today = DateUtils.dateOnly(DateTime.now());
                        final valid =
                            d.isAfter(today) &&
                            !d.isAfter(today.add(const Duration(days: 364))) &&
                            (trip['inbound'] == null ||
                                iso(d).compareTo(trip['inbound']) < 0);
                        return ChoiceChip(
                          label: Text('${d.day}/${d.month}'),
                          selected: i == 0,
                          onSelected: valid
                              ? (_) {
                                  trip['departure'] = iso(d);
                                  reload();
                                }
                              : null,
                        );
                      },
                    ),
              ],
            ),
            Wrap(
              spacing: 12,
              children: [
                ActionChip(
                  avatar: const Icon(Icons.tune),
                  label: const Text('Filtres'),
                  onPressed: () => filters(rows),
                ),
                ActionChip(
                  label: Text(cabinName(trip)),
                  onPressed: () {
                    trip['cabin'] = trip['cabin'] == 'Business'
                        ? 'Economy'
                        : 'Business';
                    reload();
                  },
                ),
                DropdownButton<String>(
                  value: sort,
                  items: [
                    for (final v in [
                      'Départ',
                      if (rows.map((e) => e['currency']).toSet().length <= 1)
                        'Prix',
                    ])
                      DropdownMenuItem(value: v, child: Text(v)),
                  ],
                  onChanged: (v) => setState(() => sort = v!),
                ),
              ],
            ),
            const Text('Préproduction · Prix indicatifs'),
            if (visible.isEmpty) ...[
              title('Aucun vol pour ces critères.'),
              OutlinedButton(
                onPressed: () {
                  direct = false;
                  hours = const RangeValues(0, 24);
                  reload();
                },
                child: const Text('Réinitialiser les filtres'),
              ),
            ],
            for (final o in visible)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: panel([
                  FlightLine(segments(o, 'outbound')),
                  const Divider(height: 25),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    runSpacing: 5,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.work, size: 17),
                          const SizedBox(width: 6),
                          Text(cabinName(trip)),
                        ],
                      ),
                      Text(
                        '${o["total"]} ${o["currency"]}',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  action('Voir le vol', () => select(o)),
                ]),
              ),
          ],
        );
      },
    ),
  );
}

Widget retry(Object? error, VoidCallback tap) => Center(
  child: Padding(
    padding: const EdgeInsets.all(20),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(errorText(error)),
        TextButton(onPressed: tap, child: const Text('Réessayer')),
      ],
    ),
  ),
);

class FlightLine extends StatelessWidget {
  final List<Json> flights;
  final bool full;
  const FlightLine(this.flights, {this.full = false, super.key});
  String clock(String raw) =>
      RegExp(r'\d\d:\d\d').firstMatch(raw)?.group(0) ?? '—';
  Widget airport(String code, String instant, bool right) {
    final date = instant.split('T').first;
    return Expanded(
      flex: 3,
      child: Column(
        crossAxisAlignment: right
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          Text(
            clock(instant),
            style: TextStyle(
              fontSize: full ? 28 : 19,
              fontWeight: FontWeight.w500,
            ),
          ),
          Text(
            cities[code] == null ? code : '$code (${cities[code]})',
            textAlign: right ? TextAlign.end : TextAlign.start,
            style: const TextStyle(fontSize: 12),
          ),
          if (full && DateTime.tryParse(date) != null)
            Text(
              dateText(date),
              style: const TextStyle(color: Colors.black54, fontSize: 12),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (flights.isEmpty) return const SizedBox();
    final first = flights.first, last = flights.last;
    final depart = first['depart'] ?? '';
    return Column(
      children: [
        Wrap(
          spacing: 12,
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Icon(Icons.flight_takeoff, color: mpepoOrange),
            Text(
              flights.map((s) => s['flight']).whereType<String>().join(' · '),
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: full ? 20 : 14,
              ),
            ),
            if (!full) Text(flights.length == 1 ? 'Direct' : 'Avec escale'),
          ],
        ),
        if (full) const Divider(height: 32) else const SizedBox(height: 18),
        Row(
          children: [
            airport(first['origin'], depart, false),
            const Expanded(
              flex: 2,
              child: Row(
                children: [
                  Expanded(child: Divider()),
                  CircleAvatar(
                    radius: 12,
                    backgroundColor: mpepoOrange,
                    child: Icon(
                      Icons.flight_takeoff,
                      color: Colors.white,
                      size: 15,
                    ),
                  ),
                  Expanded(child: Divider()),
                ],
              ),
            ),
            airport(last['destination'], last['arrive'] ?? '', true),
          ],
        ),
        if (full) ...[
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(
                child: BookingField(
                  'Date',
                  dateText(depart.split('T').first),
                  null,
                  icon: Icons.schedule,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: BookingField(
                  'Heure',
                  clock(depart),
                  null,
                  icon: Icons.schedule,
                ),
              ),
            ],
          ),
          const Divider(height: 32),
        ],
      ],
    );
  }
}
