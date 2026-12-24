part of '../../main.dart';

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int tab = 0;
  final form = const SearchForm();
  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: IndexedStack(
        index: tab,
        children: [
          form,
          if (tab == 1) const Tickets() else const SizedBox(),
          if (tab == 2) const Help() else const SizedBox(),
          if (tab == 3) const Profile() else const SizedBox(),
        ],
      ),
    ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: tab,
      onDestinationSelected: (i) => setState(() => tab = i),
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.home_outlined),
          label: 'Accueil',
        ),
        NavigationDestination(
          icon: Icon(Icons.confirmation_number_outlined),
          label: 'Billets',
        ),
        NavigationDestination(icon: Icon(Icons.support_agent), label: 'Aide'),
        NavigationDestination(
          icon: Icon(Icons.person_outline),
          label: 'Profil',
        ),
      ],
    ),
  );
}

class SearchForm extends StatefulWidget {
  const SearchForm({super.key});
  @override
  State<SearchForm> createState() => _SearchFormState();
}

class _SearchFormState extends State<SearchForm> {
  int mode = 0, adults = 1;
  bool business = false;
  final now = DateUtils.dateOnly(DateTime.now());
  late DateTime back = now.add(const Duration(days: 14));
  final legs = <Json>[];
  final recent = <Json>[];
  @override
  void initState() {
    super.initState();
    legs.add({
      'origin': 'FIH',
      'destination': 'FBM',
      'departure': iso(now.add(const Duration(days: 7))),
    });
  }

  void add() {
    final last = legs.last;
    legs.add({
      'origin': last['destination'],
      'destination': last['destination'] == 'NBO' ? 'FIH' : 'NBO',
      'departure': last['departure'],
    });
  }

  Future<void> airport(Json leg, String key) async {
    String query = '';
    final code = await sheet<String>(
      context,
      'Choisir un aéroport',
      StatefulBuilder(
        builder: (ctx, update) => Column(
          children: [
            TextField(
              autofocus: true,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Ville ou code IATA',
              ),
              onChanged: (v) => update(() => query = v.toLowerCase().trim()),
            ),
            for (final e in cities.entries.where(
              (e) => '${e.key} ${e.value}'.toLowerCase().contains(query),
            ))
              ListTile(
                leading: const Icon(Icons.flight_takeoff),
                title: Text(e.value),
                trailing: Text(e.key),
                onTap: () => Navigator.pop(ctx, e.key),
              ),
          ],
        ),
      ),
    );
    if (code != null && mounted)
      setState(() {
        final other = key == 'origin' ? 'destination' : 'origin';
        if (leg[other] == code) leg[other] = leg[key];
        leg[key] = code;
      });
  }

  Future<void> date(Json leg, bool returning) async {
    final min = returning
        ? DateTime.parse(leg['departure']).add(const Duration(days: 1))
        : now.add(const Duration(days: 1));
    final max = now.add(Duration(days: returning ? 365 : 364));
    final d = await showDatePicker(
      context: context,
      initialDate: returning ? back : DateTime.parse(leg['departure']),
      firstDate: min,
      lastDate: max,
    );
    if (d != null && mounted)
      setState(() {
        if (returning) {
          back = d;
        } else {
          leg['departure'] = iso(d);
          if (!back.isAfter(d)) back = d.add(const Duration(days: 1));
        }
      });
  }

  Future<void> passengers() async {
    int count = adults;
    final n = await sheet<int>(
      context,
      'Passagers',
      StatefulBuilder(
        builder: (ctx, update) => Column(
          children: [
            Row(
              children: [
                const Expanded(child: Text('Adultes')),
                IconButton(
                  onPressed: count == 1 ? null : () => update(() => count--),
                  icon: const Icon(Icons.remove_circle_outline),
                ),
                Text('$count'),
                IconButton.filled(
                  onPressed: count == 9 ? null : () => update(() => count++),
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('Les tarifs enfants et bébés sont indisponibles.'),
            ),
            action('Confirmer', () => Navigator.pop(ctx, count)),
          ],
        ),
      ),
    );
    if (n != null && mounted) setState(() => adults = n);
  }

  Future<void> search(Json leg) async {
    final trip = <String, dynamic>{
      ...leg,
      'adults': adults,
      'cabin': business ? 'Business' : 'Economy',
      'inbound': mode == 1 ? iso(back) : null,
    };
    setState(() {
      recent.removeWhere((e) => e.toString() == trip.toString());
      recent.insert(0, trip);
      if (recent.length > 6) recent.removeLast();
    });
    await go(context, Results(trip));
  }

  Widget city(Json leg, String key) => Expanded(
    child: InkWell(
      onTap: () => airport(leg, key),
      child: Column(
        crossAxisAlignment: key == 'origin'
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.end,
        children: [
          Text(
            key == 'origin' ? 'Départ' : 'Arrivée',
            style: Theme.of(context).textTheme.labelMedium,
          ),
          Text(
            leg[key],
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 25),
          ),
          Text(cities[leg[key]]!, overflow: TextOverflow.ellipsis),
        ],
      ),
    ),
  );
  Widget dateButton(Json leg, bool returning) => Expanded(
    child: TextButton(
      onPressed: () => date(leg, returning),
      child: Column(
        children: [
          Text(returning ? 'Retour' : 'Aller'),
          Text(dateText(returning ? iso(back) : leg['departure'])),
        ],
      ),
    ),
  );
  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Row(
        children: [
          const Icon(Icons.send_rounded, color: purple),
          const Text(
            ' Mpepo',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 21),
          ),
          const Spacer(),
          Text(Api.travelport ? 'TEST PP' : 'DÉMO'),
          IconButton.outlined(
            tooltip: 'Notifications',
            onPressed: () => go(context, const Inbox()),
            icon: const Icon(Icons.notifications_outlined),
          ),
        ],
      ),
      const SizedBox(height: 18),
      Text(
        'Où souhaitez-vous\npartir ?',
        style: Theme.of(
          context,
        ).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold),
      ),
      const SizedBox(height: 14),
      panel([
        SegmentedButton<int>(
          showSelectedIcon: false,
          style: const ButtonStyle(visualDensity: VisualDensity.compact),
          segments: const [
            ButtonSegment(value: 0, label: Text('Aller')),
            ButtonSegment(value: 1, label: Text('A/R')),
            ButtonSegment(value: 2, label: Text('Multiville')),
          ],
          selected: {mode},
          onSelectionChanged: (s) => setState(() {
            mode = s.first;
            if (mode == 2 && legs.length == 1) add();
          }),
        ),
        if (mode == 2)
          const Padding(
            padding: EdgeInsets.only(top: 12),
            child: Text(
              'Recherches séparées par trajet. Aucun billet combiné.',
            ),
          ),
        for (final leg in legs.take(mode == 2 ? legs.length : 1)) ...[
          if (mode == 2)
            Row(
              children: [
                Text('Trajet ${legs.indexOf(leg) + 1}'),
                const Spacer(),
                if (legs.length > 2)
                  IconButton(
                    onPressed: () => setState(() => legs.remove(leg)),
                    icon: const Icon(Icons.close),
                  ),
              ],
            ),
          const SizedBox(height: 18),
          Row(
            children: [
              city(leg, 'origin'),
              IconButton.outlined(
                tooltip: 'Inverser',
                onPressed: () => setState(() {
                  final old = leg['origin'];
                  leg['origin'] = leg['destination'];
                  leg['destination'] = old;
                }),
                icon: const Icon(Icons.swap_horiz),
              ),
              city(leg, 'destination'),
            ],
          ),
          const Divider(height: 28),
          Row(
            children: [
              const Icon(Icons.calendar_month_outlined),
              dateButton(leg, false),
              if (mode == 1) dateButton(leg, true),
            ],
          ),
          if (mode == 2)
            OutlinedButton(
              onPressed: () => search(leg),
              child: Text('Chercher ${routeName(leg)}'),
            ),
          const Divider(),
        ],
        if (mode == 2 && legs.length < 5)
          TextButton(
            onPressed: () => setState(add),
            child: const Text('+ Ajouter un vol'),
          ),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          children: [
            TextButton(
              onPressed: () async {
                final answer = await sheet<bool>(
                  context,
                  'Classe',
                  Column(
                    children: [
                      for (final b in [false, true])
                        ListTile(
                          title: Text(b ? 'Affaires' : 'Économie'),
                          trailing: b == business
                              ? const Icon(Icons.check_circle)
                              : null,
                          onTap: () => Navigator.pop(context, b),
                        ),
                    ],
                  ),
                );
                if (answer != null && mounted)
                  setState(() => business = answer);
              },
              child: Text(business ? 'Affaires' : 'Économie'),
            ),
            TextButton.icon(
              onPressed: passengers,
              icon: const Icon(Icons.person_outline),
              label: Text('$adults adulte${adults > 1 ? "s" : ""}'),
            ),
          ],
        ),
        if (mode != 2) action('Rechercher un vol', () => search(legs.first)),
      ]),
      title('Recherches récentes'),
      if (recent.isEmpty)
        const Text('Vos trajets apparaîtront ici après une recherche.'),
      for (final t in recent)
        Card(
          child: ListTile(
            title: Text(routeName(t)),
            subtitle: Text(detail(t)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => go(context, Results(t)),
          ),
        ),
    ],
  );
}
