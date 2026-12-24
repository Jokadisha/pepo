part of '../../main.dart';

class Checkout extends StatefulWidget {
  final Json trip, offer;
  final Json? resume;
  const Checkout(this.trip, this.offer, {super.key, this.resume});
  @override
  State<Checkout> createState() => _CheckoutState();
}

class _CheckoutState extends State<Checkout> {
  final form = GlobalKey<FormState>();
  late final String id = widget.resume?['id'] ?? const Uuid().v4();
  late final people = List.generate(
    countPeople(widget.trip),
    (_) => <String, String>{},
  );
  final seats = <int, String>{};
  final extras = <String>{};
  late Future<dynamic> prices = Api.call('services');
  bool busy = false;
  Json? record;
  @override
  void initState() {
    super.initState();
    record = widget.resume;
    if (record != null) extras.addAll((record!['fees'] as Json).keys);
  }

  String group(int i) {
    final adults = widget.trip['adults'] as int;
    final kids = widget.trip['children'] as int? ?? 0;
    if (i < adults) return 'Adulte ${i + 1}';
    if (i < adults + kids) return 'Enfant ${i - adults + 1}';
    return 'Bébé ${i - adults - kids + 1}';
  }

  Future<void> submit(int total) async {
    if (!form.currentState!.validate() || busy) return;
    if (people.any(
      (p) => ['given_name', 'family_name'].any((k) => (p[k] ?? '').isEmpty),
    )) {
      note(context, 'Complétez le prénom et le nom de chaque passager.');
      return;
    }
    setState(() => busy = true);
    try {
      record ??= await Api.call('bookings', {
        'trip': widget.trip,
        'slot': widget.offer['slot'],
        'services': extras.toList(),
        'expected_total': total,
        'request_id': id,
      });
      final result = await Api.call('bookings/$id/passengers', {
        'passengers': [
          for (int i = 0; i < people.length; i++)
            {
              ...people[i],
              if (Api.offline) ...{'category': group(i), 'seat': seats[i]},
            },
        ],
      }, 'PUT');
      if (mounted)
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => Payment(result)),
        );
    } catch (e) {
      if (mounted) {
        note(context, errorText(e));
        setState(() => busy = false);
      }
    }
  }

  Future<void> seat(int i) async {
    final value = await sheet<String>(
      context,
      'Siège souhaité · passager ${i + 1}',
      Column(
        children: [
          const Text('Simulation locale, sans attribution par la compagnie.'),
          const SizedBox(height: 12),
          if (seats[i] != null)
            TextButton(
              onPressed: () => Navigator.pop(context, ''),
              child: const Text('Libérer mon siège'),
            ),
          for (int r = 1; r <= 9; r++)
            Row(
              children: [
                for (final letter in ['A', 'B', 'C', '-', 'D', 'E', 'F'])
                  if (letter == '-')
                    const SizedBox(width: 12)
                  else
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.all(2),
                        child: FilledButton.tonal(
                          style: FilledButton.styleFrom(
                            padding: EdgeInsets.zero,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(9),
                            ),
                            side: BorderSide(
                              color: Theme.of(
                                context,
                              ).colorScheme.outlineVariant,
                            ),
                            foregroundColor: seats[i] == '$r$letter'
                                ? Colors.black
                                : Theme.of(context).colorScheme.onSurface,
                            backgroundColor: seats[i] == '$r$letter'
                                ? Colors.cyanAccent
                                : Theme.of(context).colorScheme.surface,
                            disabledBackgroundColor: Theme.of(
                              context,
                            ).disabledColor,
                          ),
                          onPressed:
                              seats.entries.any(
                                (e) => e.key != i && e.value == '$r$letter',
                              )
                              ? null
                              : () => Navigator.pop(context, '$r$letter'),
                          child: Text('$r$letter'),
                        ),
                      ),
                    ),
              ],
            ),
        ],
      ),
    );
    if (mounted && value != null)
      setState(() {
        if (value.isEmpty) {
          seats.remove(i);
        } else {
          seats[i] = value;
        }
      });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<dynamic>(
    future: prices,
    builder: (c, s) {
      if (s.hasError)
        return Scaffold(
          appBar: AppBar(),
          body: retry(
            s.error,
            () => setState(() {
              prices = Api.call('services');
            }),
          ),
        );
      if (!s.hasData)
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      final fees = s.data['per_adult_per_booking_usd'] as Json;
      final total = extras.fold<int>(
        widget.offer['total'],
        (sum, k) => sum + (fees[k] as int) * (widget.trip['adults'] as int),
      );
      return Form(
        key: form,
        child: page('Passagers', [
          title(routeName(widget.trip)),
          Text(detail(widget.trip)),
          const Text('Démonstration · utilisez uniquement des noms fictifs.'),
          for (int i = 0; i < people.length; i++)
            panel([
              title(group(i)),
              for (final field in {
                'given_name': 'Prénom',
                'family_name': 'Nom',
              }.entries)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: TextFormField(
                    initialValue: people[i][field.key],
                    maxLength: 60,
                    decoration: InputDecoration(
                      labelText: field.value,
                      counterText: '',
                    ),
                    validator: (v) =>
                        v == null || v.trim().isEmpty ? 'Champ requis' : null,
                    onChanged: (v) => people[i][field.key] = v.trim(),
                  ),
                ),
              if (!group(i).startsWith('Bébé'))
                OutlinedButton(
                  onPressed: () => seat(i),
                  child: Text(seats[i] ?? 'Choisir un siège'),
                ),
            ]),
          title('Services par adulte'),
          for (final e in {
            'lounge': 'Salon VIP',
            'assistance': 'Accompagnement',
            'extra_bag': 'Bagage supplémentaire',
          }.entries)
            CheckboxListTile(
              value: extras.contains(e.key),
              title: Text(e.value),
              subtitle: Text('${fees[e.key]} USD'),
              onChanged: busy || record != null
                  ? null
                  : (yes) => setState(() {
                      if (yes == true) {
                        extras.add(e.key);
                      } else {
                        extras.remove(e.key);
                      }
                    }),
            ),
          panel([
            title('Récapitulatif'),
            ...itinerary(widget.trip, widget.offer),
            Text('Vols · ${widget.offer["total"]} USD'),
            Text('Services · ${total - widget.offer["total"]} USD'),
          ]),
          action('Continuer · $total USD', busy ? null : () => submit(total)),
        ]),
      );
    },
  );
}

class Payment extends StatefulWidget {
  final Json booking;
  const Payment(this.booking, {super.key});
  @override
  State<Payment> createState() => _PaymentState();
}

class _PaymentState extends State<Payment> {
  final id = const Uuid().v4();
  String? method;
  bool busy = false;
  late final Timer timer;
  int get left =>
      (widget.booking['expires_at'] as int) -
      DateTime.now().millisecondsSinceEpoch ~/ 1000;
  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    timer.cancel();
    super.dispose();
  }

  Future<void> pay() async {
    final b = widget.booking;
    setState(() => busy = true);
    try {
      await Api.call('bookings/${b["id"]}/payments/simulate', {
        'request_id': id,
        'method': method,
        'currency': 'USD',
        'expected_total': b['total'],
      });
      if (!mounted) return;
      timer.cancel();
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.check_circle, color: Colors.green, size: 60),
          title: const Text('Paiement simulé réussi'),
          content: const Text('Aucun débit ni billet réel.'),
          actions: [action('Voir le dossier', () => Navigator.pop(ctx))],
        ),
      );
      if (mounted)
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (_) => Ticket(b['id'])),
          (r) => r.isFirst,
        );
    } catch (e) {
      if (mounted) {
        note(context, errorText(e));
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.booking;
    final seconds = left;
    return page('Paiement', [
      Center(child: title('${b["total"]} USD')),
      Center(
        child: Text(
          seconds <= 0
              ? 'Délai expiré'
              : 'Temps restant · ${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, "0")}',
        ),
      ),
      panel([
        title(routeName(b['trip'])),
        Text(detail(b['trip'])),
        Text(b['reference']),
        ...itinerary(b['trip'], b['offer']),
        const Divider(),
        for (final p in b['passengers'])
          Text(
            '${p["given_name"]} ${p["family_name"]}${p["seat"] == null ? "" : " · " + p["seat"]}',
          ),
      ]),
      title('Mode de paiement fictif'),
      for (final e in {
        'mpesa': 'M-Pesa',
        'orange_money': 'Orange Money',
        'airtel_money': 'Airtel Money',
        'card': 'Carte bancaire',
      }.entries)
        Card(
          child: ListTile(
            leading: Icon(
              e.key == 'card' ? Icons.credit_card : Icons.phone_android,
            ),
            title: Text(e.value),
            trailing: Icon(
              method == e.key ? Icons.check_circle : Icons.circle_outlined,
            ),
            onTap: busy ? null : () => setState(() => method = e.key),
          ),
        ),
      const SizedBox(height: 18),
      action(
        'Simuler le paiement',
        method == null || busy || seconds <= 0 ? null : pay,
      ),
      TextButton(
        onPressed: busy
            ? null
            : () => Navigator.popUntil(context, (r) => r.isFirst),
        child: const Text('Payer plus tard'),
      ),
    ]);
  }
}
