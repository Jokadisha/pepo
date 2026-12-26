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
  Future<dynamic> fetch() => Api.call(
    Api.travelport ? 'flights/travelport/search' : 'flights/search',
    trip,
  );
  void reload() => setState(() {
    request = fetch();
    sort = 'Départ';
    carrier = 'Toutes';
  });
  List<Json> segments(Json o, String leg) =>
      Api.travelport ? (o[leg] as List).cast<Json>() : [];
  String departure(Json o) => Api.travelport
      ? segments(o, 'outbound').first['depart'].toString().split('T').last
      : o['outbound'];
  String airline(Json o) => Api.travelport
      ? segments(o, 'outbound').first['flight'].toString().substring(0, 2)
      : 'Démo';
  void filters(List<Json> rows) {
    sheet<void>(
      context,
      'Filtrer les vols',
      StatefulBuilder(
        builder: (ctx, update) => Column(
          children: [
            if (Api.travelport) ...[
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
    sheet<bool>(
      context,
      'Détail du vol',
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(detail(trip)),
          if (Api.travelport) ...[
            for (final leg in ['outbound', 'inbound'])
              for (final s in segments(offer, leg))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${s["flight"]} · ${routeName(s)}'),
                  subtitle: Text(
                    '${s["depart"]} – ${s["arrive"]}'.replaceAll('T', ' '),
                  ),
                ),
            if (Api.autonomous && offer['offer_id'] != null)
              const Text('Voyageurs fictifs uniquement · Aucun billet émis')
            else
              const Text('Offre de préproduction en consultation uniquement.'),
          ] else ...[
            ...itinerary(trip, offer),
          ],
          title('Total · ${offer["total"]} ${offer["currency"]}'),
          if (Api.autonomous && offer['offer_id'] != null)
            action('Vérifier le prix', () => Navigator.pop(context, true)),
          if (!Api.travelport)
            action('Choisir ce vol', () => Navigator.pop(context, true)),
        ],
      ),
    ).then((ok) {
      if (!mounted || ok != true) return;
      if (Api.autonomous) {
        go(context, PpReview(trip, offer));
      } else {
        go(context, Checkout(trip, offer));
      }
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(trip['legs'] == null ? routeName(trip) : 'Voyage multiville'),
    ),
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
          padding: const EdgeInsets.all(16),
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
            Text(
              Api.travelport
                  ? 'Préproduction · Prix indicatifs'
                  : 'Simulation · Prix pour tous les passagers',
            ),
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
              Card(
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => select(o),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                trip['origin'],
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                            const Expanded(child: Divider()),
                            const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 10),
                              child: Icon(Icons.flight_takeoff, color: purple),
                            ),
                            const Expanded(child: Divider()),
                            Expanded(
                              child: Text(
                                trip['destination'],
                                textAlign: TextAlign.end,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 14,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              'Départ ${departure(o)}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              Api.travelport
                                  ? '${airline(o)} · ${segments(o, "outbound").length == 1 ? "Direct" : "Avec escale"}'
                                  : trip['legs'] != null
                                  ? '${trip["legs"].length} trajets'
                                  : o['returning'] == null
                                  ? 'Aller simple'
                                  : 'Retour ${o["returning"]}',
                            ),
                          ],
                        ),
                        const Divider(height: 22),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${o["total"]} ${o["currency"]}',
                                style: TextStyle(
                                  fontSize: 18,
                                  color: Theme.of(context).colorScheme.primary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const Text('Voir le vol'),
                            const Icon(Icons.chevron_right),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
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
