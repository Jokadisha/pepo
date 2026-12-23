import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../../core/api.dart';

class Results extends StatefulWidget {
  final Json trip;
  final List<Json> offers;
  const Results(this.trip, this.offers, {super.key});

  @override
  State<Results> createState() => _ResultsState();
}

String details(Json trip) {
  final dates = [trip['departure'], trip['inbound']].whereType<String>()
      .map((d) => d.split('-').reversed.join('/')).join(' – ');
  final cabin = trip['cabin'] == 'Economy' ? 'Économie' : 'Affaires';
  return '$dates\n${trip["adults"]} adulte(s) · $cabin';
}

class _ResultsState extends State<Results> {
  final ids = <int, String>{};
  bool busy = false;

  Future<void> confirm(Json offer) async {
    final trip = widget.trip;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${trip["origin"]} → ${trip["destination"]}'),
        content: Text('${details(trip)}\nDépart à ${offer["outbound"]}\n'
          'Total : ${offer["total"]} USD\n\nSimulation sans paiement ni billet.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Retour')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Simuler la réservation')),
        ],
      ),
    );
    if (!mounted || accepted != true) return;
    setState(() => busy = true);
    try {
      final record = await Api.post('bookings', {
        'trip': trip, 'slot': offer['slot'],
        'request_id': ids.putIfAbsent(offer['slot'], () => const Uuid().v4()),
      });
      if (mounted) Navigator.pop(context, record);
    } catch (_) {
      if (!mounted) return;
      setState(() => busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Confirmation indisponible. Réessayez.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final trip = widget.trip;
    return Scaffold(
      appBar: AppBar(title: Text('${trip["origin"]} → ${trip["destination"]}')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        Text(details(trip), style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 20),
        Text(Api.travelport
            ? 'Travelport · Préproduction · Consultation uniquement'
            : 'Vols fictifs · Prix total pour tous les voyageurs'),
        if (widget.offers.isEmpty)
          const Text('Aucune offre disponible pour ce trajet.'),
        if (busy) const LinearProgressIndicator(),
        for (final offer in widget.offers)
          if (Api.travelport)
            SandboxOffer(offer)
          else
          Card(color: Colors.white, child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Aller   ${offer["outbound"]}', style: Theme.of(context).textTheme.titleLarge),
              if (offer['returning'] != null) Text('Retour   ${offer["returning"]}'),
              const SizedBox(height: 16),
              FilledButton(onPressed: busy ? null : () => confirm(offer),
                child: Text('Choisir · ${offer["total"]} USD')),
            ]),
          )),
      ]),
    );
  }
}

class SandboxOffer extends StatelessWidget {
  const SandboxOffer(this.offer, {super.key});
  final Json offer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Card(
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final leg in ['outbound', 'inbound'])
            if ((offer[leg] as List).isNotEmpty) ...[
              Text(leg == 'outbound' ? 'Aller' : 'Retour', style: theme.titleMedium),
              for (final segment in (offer[leg] as List).cast<Json>())
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text('${segment["flight"]} · ${segment["origin"]} → ${segment["destination"]}\n'
                      'Départ  ${segment["depart"].replaceFirst("T", " ")}\n'
                      'Arrivée  ${segment["arrive"].replaceFirst("T", " ")}'),
                ),
            ],
          const Divider(),
          Text('Total indicatif · ${offer["total"]} ${offer["currency"]}',
              style: theme.titleMedium),
        ]),
      ),
    );
  }
}
