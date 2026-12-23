import 'package:flutter/material.dart';
import '../../core/api.dart';
import '../bookings/results.dart';

const cities = {
  'FIH':'Kinshasa', 'FBM':'Lubumbashi', 'FKI':'Kisangani',
  'KGL':'Kigali', 'NBO':'Nairobi', 'JNB':'Johannesburg',
  'ADD':'Addis-Abeba', 'ABJ':'Abidjan',
};

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  String from = 'FIH', to = 'FBM';
  int adults = 1, tab = 0;
  bool business = false, round = false, loading = false;
  final trips = <Json>[];
  final today = DateUtils.dateOnly(DateTime.now());
  late DateTime departure = today.add(const Duration(days: 7));
  late DateTime inbound = today.add(const Duration(days: 14));

  Future<void> chooseDate(bool back) async {
    final date = await showDatePicker(
      context: context,
      firstDate: (back ? departure : today).add(const Duration(days: 1)),
      lastDate: today.add(Duration(days: back ? 365 : 364)),
      initialDate: back ? inbound : departure,
    );
    if (date == null || !mounted) return;
    setState(() {
      if (back) {
        inbound = date;
      } else {
        departure = date;
        if (!inbound.isAfter(date)) inbound = date.add(const Duration(days: 1));
      }
    });
  }

  Future<void> search() async {
    setState(() => loading = true);
    final trip = {
      'origin':from, 'destination':to,
      'adults':adults, 'cabin':business ? 'Business' : 'Economy',
      'departure':departure.toIso8601String().split('T').first,
      'inbound':round ? inbound.toIso8601String().split('T').first : null,
    };
    try {
      final data = await Api.post(Api.travelport ? 'flights/travelport/search' : 'flights/search', trip) as List;
      if (!mounted) return;
      final record = await Navigator.push<Json>(context,
        MaterialPageRoute(builder: (_) => Results(trip, data.cast<Json>())));
      if (mounted && record != null) {
        setState(() {
          trips.insert(0, record);
          tab = 1;
        });
      }
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Recherche indisponible. Vérifiez les dates ou le service de recherche.')));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Widget airport(bool origin) {
    final code = origin ? from : to;
    return Expanded(child: DropdownButtonHideUnderline(child: DropdownButton<String>(
      isExpanded: true, value: code, itemHeight: 64,
      items: cities.keys.map((id) => DropdownMenuItem(value: id,
        child: Column(mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(id, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
          Text(cities[id]!, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
        ]))).toList(),
      onChanged: (value) {
        if (value == null) return;
        setState(() {
          if (value == (origin ? to : from)) {
            (from, to) = (to, from);
          } else if (origin) {
            from = value;
          } else {
            to = value;
          }
        });
      },
    )));
  }

  Widget dateTile(bool back) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: const Icon(Icons.calendar_today_outlined),
    title: Text(back ? 'Retour' : 'Départ'),
    subtitle: Text(MaterialLocalizations.of(context).formatFullDate(back ? inbound : departure)),
    onTap: () => chooseDate(back),
  );

  Widget form() => AbsorbPointer(absorbing: loading, child: Column(
    crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Card(color: Colors.white, elevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: Padding(padding: const EdgeInsets.all(18), child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SegmentedButton<bool>(showSelectedIcon: false, segments: const [
            ButtonSegment(value: false, label: Text('Aller simple')),
            ButtonSegment(value: true, label: Text('Aller-retour')),
          ], selected: {round}, onSelectionChanged: (v) => setState(() => round = v.first)),
          const SizedBox(height: 16),
          Row(children: [
            airport(true),
            IconButton.filledTonal(tooltip: 'Inverser', icon: const Icon(Icons.swap_horiz),
              onPressed: () => setState(() { (from, to) = (to, from); })),
            const SizedBox(width: 8), airport(false),
          ]),
          const Divider(),
          dateTile(false),
          if (round) dateTile(true),
          const Divider(),
          Row(children: [
            const Expanded(child: Text('Adultes')),
            IconButton(tooltip:'Retirer', onPressed: adults == 1 ? null : () => setState(() => adults--),
              icon: const Icon(Icons.remove_circle_outline)),
            Text('$adults'),
            IconButton(tooltip:'Ajouter', onPressed: adults == 9 ? null : () => setState(() => adults++),
              icon: const Icon(Icons.add_circle_outline)),
          ]),
          SwitchListTile(contentPadding: EdgeInsets.zero,
            title: Text(business ? 'Classe affaires' : 'Classe économique'),
            value: business, onChanged: (v) => setState(() => business = v)),
          FilledButton.icon(onPressed: loading ? null : search,
            icon: const Icon(Icons.flight_takeoff),
            label: Text(loading ? 'Recherche…' : 'Rechercher un vol')),
        ]))),
      const SizedBox(height: 18),
      Text('Explorer l’Afrique', style: Theme.of(context).textTheme.titleLarge),
      Wrap(spacing: 8, children: [
        for (final id in ['KGL','JNB','NBO','ABJ'].where((id) => id != from))
          ChoiceChip(label: Text(cities[id]!), selected: id == to,
            onSelected: (_) => setState(() => to = id)),
      ]),
    ]));

  @override
  Widget build(BuildContext context) => Scaffold(
    bottomNavigationBar: NavigationBar(selectedIndex: tab,
      onDestinationSelected: (i) { if (!loading) setState(() => tab = i); },
      destinations: const [
        NavigationDestination(icon: Icon(Icons.travel_explore), label: 'Réserver'),
        NavigationDestination(icon: Icon(Icons.luggage_outlined), label: 'Mes voyages'),
      ]),
    body: Stack(children: [
      Container(height: 265, decoration: const BoxDecoration(
        gradient: LinearGradient(colors: [Color(0xff32132e), Color(0xff932e50)]),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(42)))),
      SafeArea(child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 580),
        child: ListView(padding: const EdgeInsets.all(16), children: [
          const Row(children: [
            Icon(Icons.air_rounded, color: Color(0xffffd697), size: 36),
            Text(' mpepo', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 24, color: Colors.white)),
            Spacer(), Text(Api.travelport ? 'TEST PP' : 'DÉMO', style: TextStyle(color: Color(0xffffd697), letterSpacing: 2)),
          ]),
          const SizedBox(height: 24),
          Text(tab == 0 ? 'Où allez-vous ?' : 'Mes voyages',
            style: const TextStyle(fontFamily: 'serif', fontSize: 32, color: Colors.white)),
          const SizedBox(height: 18),
          if (tab == 0) form() else ...[
            const Card(child: ListTile(title: Text('Simulations de cette session'),
              subtitle: Text('Aucun billet émis. La liste disparaît à la fermeture.'))),
            for (final r in trips) Card(child: ListTile(
              title: Text('${r["trip"]["origin"]} → ${r["trip"]["destination"]} · ${r["offer"]["total"]} USD'),
              subtitle: Text('${details(r["trip"])}\nDépart ${r["offer"]["outbound"]} · ${r["reference"]}'),
            )),
          ],
        ])))),
    ]),
  );
}
