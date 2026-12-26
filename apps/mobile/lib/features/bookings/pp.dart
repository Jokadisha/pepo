part of '../../main.dart';

const _pp = 'flights/travelport';

class PrivateHome extends StatefulWidget {
  const PrivateHome({super.key});
  @override
  State<PrivateHome> createState() => _PrivateHomeState();
}

class _PrivateHomeState extends State<PrivateHome> {
  bool busy = true, active = false;
  int tab = 0;
  String? message;
  final code = TextEditingController();
  @override
  void initState() {
    super.initState();
    connect();
  }
  @override
  void dispose() {
    code.dispose();
    super.dispose();
  }
  Future<void> connect() async {
    setState(() { busy = true; message = null; });
    try {
      final value = code.text.trim();
      if (value.isNotEmpty) {
        if (!RegExp(r'^[a-f0-9]{32}$').hasMatch(value)) throw ApiError(401);
        await Api.vault.write(key: Api.key, value: value);
        code.clear();
      }
      if (await Api.vault.read(key: Api.key) == null) return;
      await Api.call('$_pp/holds');
      if (mounted) setState(() => active = true);
    } catch (e) {
      if (mounted) setState(() => message = e is ApiError && e.code == 401
        ? 'Code refusé. Vérifiez le code privé du VPS.'
        : 'Connexion HTTPS impossible. Vérifiez le réseau et le certificat.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
  @override
  Widget build(BuildContext context) {
    if (!active) return page('Mpepo · Accès privé', [
      const SizedBox(height: 42),
      const Icon(Icons.lock_outline, color: purple, size: 60),
      title('Connecter ce téléphone'),
      const Text('Travelport en préproduction. Utilisez le code privé affiché par le serveur Mpepo.'),
      const SizedBox(height: 20),
      TextField(controller: code, obscureText: true, autocorrect: false,
        enableSuggestions: false, enabled: !busy, decoration: const InputDecoration(labelText: 'Code privé')),
      if (message != null) Text(message!),
      const SizedBox(height: 16),
      action(busy ? 'Connexion…' : 'Se connecter', busy ? null : connect),
    ]);
    return Scaffold(
      body: SafeArea(child: tab == 0 ? const SearchForm() : tab == 1
        ? const PpHistory() : page('Accès de test', [
          title('Travelport · Préproduction'),
          const Text('Voyageurs fictifs uniquement. Les dossiers ne permettent pas de voyager. Aucun paiement.'),
          action('Déconnecter ce téléphone', () async {
            await Api.vault.delete(key: Api.key);
            if (mounted) setState(() { active = false; tab = 0; });
          }),
        ])),
      bottomNavigationBar: NavigationBar(selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.flight_takeoff), label: 'Vols'),
          NavigationDestination(icon: Icon(Icons.bookmark_outline), label: 'Dossiers'),
          NavigationDestination(icon: Icon(Icons.lock_outline), label: 'Accès'),
        ]),
    );
  }
}

class PpReview extends StatefulWidget {
  final Json trip, offer;
  const PpReview(this.trip, this.offer, {super.key});
  @override
  State<PpReview> createState() => _PpReviewState();
}

class _PpReviewState extends State<PpReview> {
  late final Future<dynamic> quote = Api.call('$_pp/price', {'offer_id': widget.offer['offer_id']});
  bool sent = false;
  Future<void> reserve(Json price) async {
    if (sent) return;
    setState(() => sent = true);
    final id = price['quote_id'] as String;
    Json? row;
    try {
      row = await Api.call('$_pp/holds', {'quote_id': id}) as Json;
    } catch (_) {
      // Never replay a commit. Recover by looking up the same quote.
      try { row = await Api.call('$_pp/holds/$id') as Json; } catch (_) {}
    }
    if (!mounted) return;
    Navigator.of(context).pushReplacement(MaterialPageRoute<void>(
      builder: (_) => PpRecord(row ?? {'id': id, 'status': 'unknown'})));
  }
  @override
  Widget build(BuildContext context) => FutureBuilder<dynamic>(
    future: quote, builder: (context, snap) {
      final q = snap.data;
      return page('Vérifier la réservation', [
        title(routeName(widget.trip)), Text(detail(widget.trip)),
        for (final leg in ['outbound', 'inbound'])
          for (final s in widget.offer[leg])
            ListTile(title: Text('${s["flight"]} · ${routeName(s)}'),
              subtitle: Text('${s["depart"]} – ${s["arrive"]}'.replaceAll('T', ' '))),
        if (snap.hasError) const Text('Tarif non confirmé. Revenez à la recherche et actualisez les offres.')
        else if (q == null) const LinearProgressIndicator()
        else ...[
          panel([
            if (q['changed'] == true) Text('Tarif modifié depuis la recherche · ${widget.offer["total"]} ${widget.offer["currency"]} auparavant'),
            title('Total vérifié · ${q["total"]} ${q["currency"]}'),
            const Text('Devis valable jusqu’à 3 minutes. La confirmation crée un dossier de test chez Travelport, avec des passagers fictifs. Aucun débit ni billet.'),
          ]),
          action(sent ? 'Création en cours…' : 'Confirmer la réservation de test',
            sent ? null : () => reserve(q as Json)),
        ],
      ]);
    });
}

class PpHistory extends StatefulWidget {
  const PpHistory({super.key});
  @override
  State<PpHistory> createState() => _PpHistoryState();
}

class _PpHistoryState extends State<PpHistory> {
  Future<dynamic> records = Api.call('$_pp/holds');
  void reload() => setState(() => records = Api.call('$_pp/holds'));
  @override
  Widget build(BuildContext context) => FutureBuilder<dynamic>(
    future: records, builder: (context,snap) => page('Mes dossiers de test', [
      if (snap.hasError) retry(snap.error, reload)
      else if (!snap.hasData) const LinearProgressIndicator()
      else ...[
        if ((snap.data as List).isEmpty) const Text('Aucune réservation de test.'),
        for (final row in snap.data as List)
          Card(child: ListTile(leading: const Icon(Icons.flight, color: purple),
            title: Text(row['locator'] == null ? 'Dossier sans PNR confirmé' : 'PNR · ${row["locator"]}'),
            subtitle: Text(_status(row['status'])), trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              await go(context, PpRecord(row as Json));
              if (mounted) reload();
            })),
      ],
    ]));
}

String _status(String state) => switch (state) {
  'held' => 'Réservation de test · Sans billet',
  'cancelled' => 'Réservation annulée',
  'price_changed' => 'Tarif modifié · Relancez la recherche',
  'commit_pending' => 'Confirmation en attente',
  'cancel_pending' => 'Annulation en attente',
  _ => 'État incertain · Vérifiez avant toute nouvelle réservation',
};

class PpRecord extends StatefulWidget {
  final Json initial;
  const PpRecord(this.initial,{super.key});
  @override
  State<PpRecord> createState() => _PpRecordState();
}

class _PpRecordState extends State<PpRecord> {
  late Json row = widget.initial;
  bool busy = false, uncertain = false;
  Future<void> refresh([bool cancel = false]) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final value = await Api.call('$_pp/holds/${row["id"]}',null,cancel ? 'DELETE' : 'GET');
      if (mounted) setState(() { row = value as Json; uncertain = false; });
    } catch (_) {
      if (mounted) setState(() => uncertain = true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
  @override
  Widget build(BuildContext context) => page('Dossier Travelport', [
    panel([
      const Icon(Icons.confirmation_number_outlined, size: 42, color: purple),
      title(uncertain ? 'État non vérifié' : _status(row['status'])),
      if (row['locator'] != null) ...[
        const Text('Référence PNR de test'),
        SelectableText(row['locator'], style: const TextStyle(fontSize: 30, fontWeight: FontWeight.bold, letterSpacing: 4)),
      ],
      for (final leg in ['outbound', 'inbound'])
        for (final s in row[leg] ?? [])
          ListTile(contentPadding: EdgeInsets.zero,
            title: Text('${s["flight"]} · ${routeName(s)}'),
            subtitle: Text('${s["depart"]} – ${s["arrive"]}'.replaceAll('T',' '))),
      if (row['adults'] != null) Text('Adultes · ${row["adults"]}'),
      if (row['total'] != null) Text('${row["total"]} ${row["currency"]}'),
      const Text('Préproduction · Ne permet pas de voyager'),
    ]),
    if (busy) const LinearProgressIndicator(),
    action('Actualiser le dossier', busy ? null : () => refresh()),
    if (!uncertain && row['status'] == 'held')
      OutlinedButton(onPressed: busy ? null : () async {
        final confirmed = await sheet<bool>(context, 'Annuler cette réservation de test ?',
          action('Confirmer l’annulation', () => Navigator.pop(context,true)));
        if (mounted && confirmed == true) await refresh(true);
      }, child: const Text('Annuler la réservation')),
  ]);
}
