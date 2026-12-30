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
          if (tab == 1) const PpHistory() else const SizedBox(),
          if (tab == 2) const Help() else const SizedBox(),
          if (tab == 3) const Profile() else const SizedBox(),
        ],
      ),
    ),
    bottomNavigationBar: NavigationBar(
      backgroundColor: Colors.white,
      indicatorColor: const Color(0xfff1e5ff),
      selectedIndex: tab,
      onDestinationSelected: (i) => setState(() => tab = i),
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.home_outlined),
          selectedIcon: Icon(Icons.home, color: purple),
          label: 'Accueil',
        ),
        NavigationDestination(
          icon: Icon(Icons.confirmation_number_outlined),
          selectedIcon: Icon(Icons.confirmation_number, color: purple),
          label: 'Billets',
        ),
        NavigationDestination(icon: Icon(Icons.support_agent), selectedIcon: Icon(Icons.support_agent, color: purple), label: 'Aide'),
        NavigationDestination(
          icon: Icon(Icons.person_outline),
          selectedIcon: Icon(Icons.person, color: purple),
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
  DateTime? back;
  final legs = <Json>[];
  final recent = <Json>[];
  List<Json> news = const [];
  Json? wallet;
  Future<void> loadPoints() async {
    try {
      final data = await Api.call('account/points') as Json;
      if (mounted) setState(() => wallet = data);
    } catch (_) {
      // Ancien serveur ou connexion interrompue.
    }
  }

  Future<void> loadNews() async {
    try {
      final rows = await Api.call('account/news') as List;
      if (mounted) setState(() => news = rows.whereType<Json>().toList());
    } catch (_) {
      // La recherche reste disponible sur les serveurs sans campagnes.
    }
  }

  final formKey = GlobalKey();
  static const destinations = [
    (name: 'Chutes de Zongo', country: 'RDC', code: 'FIH', description: 'Depuis Kinshasa, partez à la découverte des cascades du Kongo Central.', author: 'Justina Magdalena', license: '4.0', source: 'Zongo_falls_DR_Congo.jpg'),
    (name: 'Grand-Bassam', country: 'Côte d’Ivoire', code: 'ABJ', description: 'Après votre arrivée à Abidjan, rejoignez les plages de Grand-Bassam au bord de l’Atlantique.', author: 'Nova3web', license: '2.0', source: 'Grand-Bassam-Plage.jpg'),
    (name: 'Parc d’Amboseli', country: 'Kenya', code: 'NBO', description: 'Depuis Nairobi, poursuivez votre voyage vers les plaines d’Amboseli pour observer les éléphants.', author: 'Action4ifaw', license: '4.0', source: 'Elephants_in_Amboseli_Kenya.jpg'),
  ];
  @override
  void initState() {
    super.initState();
    restore();
    if (Api.autonomous && Api.session != null) {
      unawaited(loadNews());
      unawaited(loadPoints());
    }
    legs.add({
      'origin': '', 'destination': '', 'departure': '',
    });
  }

  Future<void> restore() async {
    try {
      final stored = await localVault.read(key: localKey('recent'));
      if (stored == null || !mounted || recent.isNotEmpty) return;
      final items = (jsonDecode(stored) as List).cast<Json>().where(
        (row) => row['departure'].toString().compareTo(iso(now)) > 0,
      );
      setState(() => recent.addAll(items));
    } catch (_) {
      if (mounted) note(context, 'Historique local indisponible.');
    }
  }

  Future<void> persist() async {

    try {
      await localVault.write(
        key: localKey('recent'),
        value: jsonEncode(recent),
      );
    } catch (_) {
      if (mounted) note(context, 'Historique non enregistré.');
    }
  }

  void add() {
    final last = legs.last;
    legs.add({
      'origin': last['destination'],
      'destination': '', 'departure': '',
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
            if (RegExp(r'^[a-z]{3}$').hasMatch(query) && !cities.containsKey(query.toUpperCase()))
              ListTile(title: Text('Code IATA · ${query.toUpperCase()}'),
                onTap: () => Navigator.pop(ctx, query.toUpperCase()))
            else if (!cities.entries.any(
              (e) => '${e.key} ${e.value}'.toLowerCase().contains(query),
            ))
              const ListTile(
                title: Text('Saisissez les trois lettres du code IATA.'),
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
    if (returning && leg['departure'] == '') {
      note(context, 'Choisissez d’abord la date de départ.');
      return;
    }
    final min = returning
        ? DateTime.parse(leg['departure']).add(const Duration(days: 1))
        : now.add(const Duration(days: 1));
    final max = now.add(Duration(days: returning ? 365 : 364));
    final d = await showDatePicker(
      context: context,
      initialDate: returning ? back ?? min : DateTime.tryParse(leg['departure']) ?? min,
      firstDate: min,
      lastDate: max,
    );
    if (d != null && mounted)
      setState(() {
        if (returning) {
          back = d;
        } else {
          leg['departure'] = iso(d);
          if (back != null && !back!.isAfter(d)) back = null;
        }
      });
  }

  Future<void> passengers() async {
    int a = adults;
    final ok = await sheet<bool>(
      context,
      'Passagers',
      StatefulBuilder(
        builder: (ctx, update) {
          Widget counter(
            String label,
            String hint,
            int value,
            int min,
            int max,
            ValueChanged<int> set,
          ) => Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label),
                    Text(hint, style: Theme.of(ctx).textTheme.bodySmall),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Retirer · $label',
                onPressed: value <= min
                    ? null
                    : () => update(() => set(value - 1)),
                icon: const Icon(Icons.remove_circle_outline),
              ),
              Text('$value'),
              IconButton.filled(
                tooltip: 'Ajouter · $label',
                onPressed: value >= max
                    ? null
                    : () => update(() => set(value + 1)),
                icon: const Icon(Icons.add),
              ),
            ],
          );
          return Column(
            children: [
              counter(
                'Adultes',
                '12 ans et plus',
                a,
                1,
                9,
                (v) => a = v,
              ),
              const Text('Les réservations sont ouvertes aux adultes.'),
              action('Confirmer', () => Navigator.pop(ctx, true)),
            ],
          );
        },
      ),
    );
    if (ok == true && mounted)
      setState(() {
        adults = a;

      });
  }

  Future<void> search(Json leg) async {
    if (leg['origin'] == '' || leg['destination'] == '' || leg['departure'] == '' || (mode == 1 && back == null)) {
      note(context, 'Renseignez les aéroports et les dates du voyage.');
      return;
    }
    final trip = <String, dynamic>{
      ...leg,
      'adults': adults,
      'cabin': business ? 'Business' : 'Economy',
      'inbound': mode == 1 ? iso(back!) : null,
    };
    setState(() {
      recent.removeWhere((e) => e.toString() == trip.toString());
      recent.insert(0, trip);
      if (recent.length > 6) recent.removeLast();
    });
    unawaited(persist());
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
            key == 'origin' ? 'Ville de départ' : 'Ville d’arrivée',
            style: Theme.of(context).textTheme.labelMedium,
          ),
          const SizedBox(height: 6),
          if (leg[key] != '') ...[
            Text(leg[key], style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 25)),
            if (cities.containsKey(leg[key]))
              Text(cities[leg[key]]!, overflow: TextOverflow.ellipsis),
          ],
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
          Text((returning ? back == null : leg['departure'] == '') ? 'Date' : dateText(returning ? iso(back!) : leg['departure'])),
        ],
      ),
    ),
  );
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.all(16),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(
        children: [
          const Icon(Icons.send_rounded, color: purple),
          const Text(
            ' Mpepo',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 21),
          ),
          const Spacer(),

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
      KeyedSubtree(key: formKey, child: panel([
        SegmentedButton<int>(
          showSelectedIcon: false,
          style: const ButtonStyle(visualDensity: VisualDensity.compact,
            padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 3)),
            textStyle: WidgetStatePropertyAll(TextStyle(fontFamily: 'Roboto', fontSize: 12, fontWeight: FontWeight.w600))),
          segments: const [
            ButtonSegment(value: 0, label: Text('Aller simple', textAlign: TextAlign.center)),
            ButtonSegment(value: 1, label: Text('Aller - Retour', textAlign: TextAlign.center)),
            ButtonSegment(value: 2, label: Text('Multi - Ville', textAlign: TextAlign.center)),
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
                icon: const Icon(Icons.swap_horiz, color: purple),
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
              child: Text(leg['origin'] == '' || leg['destination'] == '' ? 'Rechercher ce trajet' : 'Chercher ${routeName(leg)}'),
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
              label: Text(
                '$adults adulte${adults > 1 ? "s" : ""}',
              ),
            ),
          ],
        ),
        if (mode != 2)
          action('Rechercher un vol', () => search(legs.first)),
      ])),
      Row(
        children: [
          Expanded(child: title('Recherches récentes')),
          if (recent.isNotEmpty)
            IconButton(
              tooltip: 'Effacer',
              onPressed: () {
                setState(recent.clear);
                unawaited(persist());
              },
              icon: const Icon(Icons.delete_outline),
            ),
        ],
      ),
      if (recent.isEmpty) ...[
        const Text(
          'Choisissez une destination pour préparer votre première recherche.',
        ),
      ],
      for (final t in recent)
        Card(
          child: ListTile(
            title: Text(routeName(t)),
            subtitle: Text(detail(t)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => go(context, Results(t)),
          ),
        ),
      if (news.isNotEmpty) title('Actualités Mpepo'),
      for (final item in news)
        Card(
          child: ListTile(
            title: Text(item['title'] as String),
            subtitle: Text(item['note'] as String),
          ),
        ),
      title('Découverte'),
      SizedBox(height: 206, child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: destinations.length,
        separatorBuilder: (_, index) => const SizedBox(width: 14),
        itemBuilder: (context, i) {
          final place = destinations[i];
          final photo = 'assets/discover$i.jpg';
          return SizedBox(width: 260, child: Material(
            borderRadius: BorderRadius.circular(22), clipBehavior: Clip.antiAlias,
            child: Ink.image(image: AssetImage(photo), fit: BoxFit.cover,
              child: InkWell(onTap: () => sheet<void>(context, place.name, Column(
                crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  ClipRRect(borderRadius: BorderRadius.circular(16), child: Image.asset(photo)),
                  title(place.country),
                  Text(place.description),
                  TextButton(onPressed: () => launchUrl(Uri.parse('https://commons.wikimedia.org/wiki/File:${place.source}')),
                    child: Text('Photo recadrée · ${place.author} · CC BY-SA ${place.license}')),
                  TextButton(onPressed: () => launchUrl(Uri.parse('https://creativecommons.org/licenses/by-sa/${place.license}/')),
                    child: const Text('Licence de la photo')),
                  action('Arriver à ${cities[place.code]}', () {
                    Navigator.pop(context);
                    setState(() {
                      if (legs.first['origin'] == place.code) legs.first['origin'] = '';
                      legs.first['destination'] = place.code;
                    });
                    Scrollable.ensureVisible(formKey.currentContext!, duration: const Duration(milliseconds: 400));
                  }),
                ],
              )), child: Container(
                padding: const EdgeInsets.all(16),
                decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter,
                  end: Alignment.bottomCenter, colors: [Colors.transparent, Color(0xcc120827)])),
                child: Column(mainAxisAlignment: MainAxisAlignment.end, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(place.country, style: const TextStyle(color: Colors.white)),
                  Text(place.name, style: const TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.bold)),
                ]),
              )),
            ),
          ));
        },
      )),
      const SizedBox(height: 24),
      Container(
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(22),
          gradient: const LinearGradient(colors: [Color(0xff39086f), purple])),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.stars_rounded, color: Color(0xffffdf85), size: 36),
          SizedBox(height: 12),
          Text('Points Mpepo', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 22)),
          SizedBox(height: 6),
          if (wallet == null)
            const Text('Solde indisponible', style: TextStyle(color: Colors.white))
          else ...[
            Text('${wallet!["tier"]} · ${wallet!["points"]} points · ${wallet!["credit"]} USD',
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            if (wallet!['expires'] != null)
              Text('Expiration le ${wallet!["expires"].toString().split("T").first}',
                style: const TextStyle(color: Colors.white)),
            const Text('100 points = 1 USD sur une prochaine réservation. Parrainez un proche et gagnez 200 points après validation de son adresse.',
              style: TextStyle(color: Colors.white, height: 1.45)),
            SelectableText('Code · ${wallet!["referral"]}', style: const TextStyle(color: Colors.white)),
          ],
          TextButton(onPressed: loadPoints, child: const Text('Actualiser le solde', style: TextStyle(color: Colors.white))),
        ]),
      ),
    ]),
  );
}
