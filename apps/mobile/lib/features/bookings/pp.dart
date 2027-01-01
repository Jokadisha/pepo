part of '../../main.dart';

const _pp = 'flights/travelport';

class PrivateHome extends StatefulWidget {
  const PrivateHome({super.key});
  @override
  State<PrivateHome> createState() => _PrivateHomeState();
}

class _PrivateHomeState extends State<PrivateHome> {
  bool busy = false,
      active = false,
      signup = false,
      hidden = true,
      quick = false;
  final email = TextEditingController();
  final password = TextEditingController();
  final referral = TextEditingController();
  final repeat = TextEditingController();
  final otp = TextEditingController();
  final replacement = TextEditingController();
  bool migration = false;
  final config = TextEditingController();
  bool configured = !Api.portable;
  Future<void> loadConfig() async {
    try {
      String? stored;
      try {
        stored = await rootBundle.loadString('assets/mpepo-https.txt');
      } on FlutterError {
        // Generic builds ask the operator for the public configuration once.
        stored = await Api.vault.read(key: Api.configKey);
      }
      if (stored == null) return;
      await Api.configure(stored);
      if (mounted) setState(() => configured = true);
    } catch (_) {
      if (mounted) setState(() => message = 'Configuration HTTPS illisible.');
    }
  }

  Future<void> saveConfig() async {
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await Api.configure(config.text.trim(), save: true);
      if (mounted)
        setState(() {
          configured = true;
          config.clear();
        });
    } catch (e) {
      if (mounted)
        setState(
          () => message = e is FormatException
              ? 'Copiez l’adresse HTTPS et tout le certificat public.'
              : 'Vérifiez le certificat, le réseau et le serveur Mpepo.',
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  final auth = LocalAuthentication();
  String? message, challenge;
  Timer? timer;
  int seconds = 0;

  @override
  void initState() {
    super.initState();
    if (Api.portable) loadConfig();
    checkDevice();
  }

  Future<void> checkDevice() async {
    try {
      await Api.vault.delete(key: 'mpepo.private.operator.v1');
      if (await Api.vault.containsKey(key: Api.sessionKey) &&
          await auth.isDeviceSupported() &&
          mounted) {
        setState(() => quick = true);
      }
    } catch (_) {
      // Password login remains available without native authentication.
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    for (final c in [
      email,
      password,
      referral,
      repeat,
      otp,
      replacement,
      config,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> unlock() async {
    if (busy) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      if (!await auth.authenticate(
            localizedReason: 'Déverrouiller votre session Mpepo',
          ) ||
          !mounted)
        return;
      Api.session = await Api.vault.read(key: Api.sessionKey);
      if (Api.session == null) throw ApiError(401);
      final data = await Api.call('account/session');
      if (mounted) {
        Api.uid = data['uid'];
        setState(() => active = true);
      }
    } catch (e) {
      Api.session = null;
      if (e is ApiError && e.code == 401) {
        quick = false;
        await Api.vault.delete(key: Api.sessionKey);
      }
      if (mounted)
        setState(
          () =>
              message = 'Utilisez votre adresse e-mail et votre mot de passe.',
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void waitForCode(String value) {
    timer?.cancel();
    otp.clear();
    setState(() {
      challenge = value;
      seconds = 60;
    });
    timer = Timer.periodic(const Duration(seconds: 1), (t) {
      setState(() => seconds--);
      if (seconds == 0) t.cancel();
    });
  }

  Future<void> submit({bool resend = false}) async {
    if (busy) return;
    final verifying = challenge != null && !resend;
    final secret = migration ? replacement.text : password.text;
    final length = secret.runes.length;
    if (verifying && otp.text.length != 6) {
      setState(() => message = 'Saisissez les six chiffres reçus par e-mail.');
      return;
    }
    if (!verifying &&
        (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email.text.trim()) ||
            length < 8 ||
            length > 16 ||
            (signup && password.text != repeat.text))) {
      setState(
        () => message =
            'Vérifiez l’adresse e-mail et le mot de passe (8 à 16 caractères)${signup ? ' ainsi que sa confirmation' : ''}.',
      );
      return;
    }
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final result = await Api.call(
        verifying
            ? 'account/verify'
            : signup
            ? 'account/register'
            : migration
            ? 'account/migrate'
            : 'account/login',
        {
          'email': email.text.trim(),
          if (signup && !verifying && referral.text.trim().isNotEmpty)
            'referral': referral.text.trim().toUpperCase(),
          if (verifying) ...{
            'challenge': challenge,
            'code': otp.text,
          } else ...{
            'password': secret,
            if (migration) 'previous': password.text,
          },
        },
      );
      if (!mounted) return;
      if (result['challenge'] != null) {
        waitForCode(result['challenge']);
        return;
      }
      final token = result['session'] as String;
      await Api.vault.write(key: Api.sessionKey, value: token);
      if (!mounted) return;
      timer?.cancel();
      Api.uid = result['uid'];
      Api.session = token;
      password.clear();
      replacement.clear();
      repeat.clear();
      otp.clear();
      setState(() => active = true);
    } catch (e) {
      if (mounted)
        setState(
          () => message = switch (e) {
            ApiError(code: 400) =>
              'Code incorrect ou expiré. Vérifiez le dernier e-mail reçu.',
            ApiError(code: 401) => 'Adresse ou mot de passe incorrect.',
            ApiError(code: 409) => 'Adresse déjà utilisée. Connectez-vous.',
            ApiError(code: 422) =>
              signup
                  ? 'Vérifiez votre adresse et le code de parrainage éventuel.'
                  : 'Vérifiez les informations saisies.',
            ApiError(code: 429) =>
              'Trop de tentatives. Patientez avant de réessayer.',
            ApiError(code: 503) =>
              'Envoi de l’e-mail indisponible. Réessayez plus tard.',
            _ => 'Connexion impossible. Vérifiez votre réseau.',
          },
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!configured)
      return page('Mpepo Test', [
        const SizedBox(height: 24),
        const Icon(Icons.verified_user_outlined, size: 58, color: mpepoOrange),
        title('Configurer la connexion HTTPS'),
        const Text(
          'Une seule fois, copiez l’adresse et le certificat public affichés dans votre propre terminal Hostinger. Ne collez aucune clé privée.',
        ),
        const SizedBox(height: 20),
        TextField(
          controller: config,
          enabled: !busy,
          autocorrect: false,
          enableSuggestions: false,
          minLines: 4,
          maxLines: 7,
          maxLength: 8192,
          decoration: const InputDecoration(
            labelText: 'Adresse HTTPS et certificat public',
          ),
        ),
        if (message != null) Text(message!),
        action(
          busy ? 'Vérification…' : 'Vérifier la connexion',
          busy ? null : saveConfig,
        ),
      ]);
    if (active) return const Home();
    if (challenge != null)
      return page('Vérification', [
        const SizedBox(height: 38),
        const Icon(
          Icons.mark_email_unread_outlined,
          size: 64,
          color: mpepoOrange,
        ),
        title('Vérifiez votre adresse e-mail'),
        Text(
          'Entrez le code à 6 chiffres envoyé à ${email.text.trim()}. Il reste valable 5 minutes.',
        ),
        const SizedBox(height: 22),
        TextField(
          controller: otp,
          enabled: !busy,
          keyboardType: TextInputType.number,
          autofillHints: const [AutofillHints.oneTimeCode],
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          maxLength: 6,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 24, letterSpacing: 7),
          decoration: const InputDecoration(labelText: 'Code de vérification'),
        ),
        if (message != null) Text(message!),
        action(
          busy ? 'Patientez…' : 'Valider le code',
          busy ? null : () => submit(),
        ),
        TextButton(
          onPressed: busy || seconds > 0 ? null : () => submit(resend: true),
          child: Text(
            seconds > 0
                ? 'Renvoyer le code dans ${seconds}s'
                : 'Renvoyer le code',
          ),
        ),
        TextButton(
          onPressed: busy
              ? null
              : () {
                  timer?.cancel();
                  setState(() {
                    challenge = null;
                    message = null;
                    otp.clear();
                  });
                },
          child: const Text('Modifier mes informations'),
        ),
      ]);
    return page('Mpepo', [
      const SizedBox(height: 28),
      const Icon(Icons.flight, size: 64, color: mpepoOrange),
      title(signup ? 'Créer mon compte' : 'Bienvenue à bord'),
      TextField(
        controller: email,
        enabled: !busy,
        autocorrect: false,
        keyboardType: TextInputType.emailAddress,
        decoration: const InputDecoration(labelText: 'Adresse e-mail'),
      ),
      const SizedBox(height: 16),
      if (signup) ...[
        TextField(
          controller: referral,
          enabled: !busy,
          autocorrect: false,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(
            labelText: 'Code de parrainage (facultatif)',
          ),
        ),
        const SizedBox(height: 12),
      ],
      TextField(
        controller: password,
        enabled: !busy,
        obscureText: hidden,
        autocorrect: false,
        enableSuggestions: false,
        onChanged: (v) {
          final legacy = !signup && v.runes.length > 16;
          if (legacy != migration)
            setState(() {
              migration = legacy;
              replacement.clear();
            });
        },
        decoration: InputDecoration(
          labelText: migration ? 'Ancien mot de passe' : 'Mot de passe',
          helperText: migration
              ? 'Mise à jour requise pour les anciens comptes'
              : '8 à 16 caractères',
          suffixIcon: IconButton(
            onPressed: () => setState(() => hidden = !hidden),
            icon: Icon(
              hidden
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined,
            ),
          ),
        ),
      ),
      if (migration) ...[
        const SizedBox(height: 16),
        TextField(
          controller: replacement,
          enabled: !busy,
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          decoration: const InputDecoration(
            labelText: 'Nouveau mot de passe',
            helperText: '8 à 16 caractères',
          ),
        ),
      ],
      if (signup) ...[
        const SizedBox(height: 16),
        TextField(
          controller: repeat,
          enabled: !busy,
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          decoration: const InputDecoration(
            labelText: 'Confirmer le mot de passe',
          ),
        ),
      ],
      if (message != null) Text(message!),
      const SizedBox(height: 22),
      action(
        busy
            ? 'Patientez…'
            : (signup || migration)
            ? 'Recevoir mon code'
            : 'Se connecter',
        busy ? null : () => submit(),
      ),
      if (quick && !signup)
        OutlinedButton.icon(
          onPressed: busy ? null : unlock,
          icon: const Icon(Icons.fingerprint),
          label: const Text('Déverrouiller avec le téléphone'),
        ),
      TextButton(
        onPressed: busy
            ? null
            : () => setState(() {
                signup = !signup;
                migration = false;
                replacement.clear();
                password.clear();
                repeat.clear();
                message = null;
                hidden = true;
              }),
        child: Text(signup ? 'Déjà inscrit ? Se connecter' : 'Créer un compte'),
      ),
    ]);
  }
}

class PpReview extends StatefulWidget {
  final Json trip, offer, manifest;
  const PpReview(this.trip, this.offer, this.manifest, {super.key});
  @override
  State<PpReview> createState() => _PpReviewState();
}

class _PpReviewState extends State<PpReview> {
  late final Future<dynamic> quote = Api.call('$_pp/price', {
    'offer_id': widget.offer['offer_id'],
  });
  bool sent = false;
  Future<void> reserve(Json price) async {
    if (sent) return;
    setState(() => sent = true);
    final id = price['quote_id'] as String;
    Json? row;
    try {
      row =
          await Api.call('$_pp/holds', {'quote_id': id, ...widget.manifest})
              as Json;
    } catch (e) {
      if (e is ApiError && [404, 409, 422].contains(e.code)) {
        if (mounted) {
          note(
            context,
            e.code == 422
                ? 'Vérifiez les passagers.'
                : 'Tarif expiré ou modifié. Relancez la recherche.',
          );
          Navigator.pop(context);
        }
        return;
      }
      // Never replay a commit. Recover by looking up the same quote.
      try {
        row = await Api.call('$_pp/holds/$id') as Json;
      } catch (_) {}
    }
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(
        builder: (_) => PpRecord(row ?? {'id': id, 'status': 'unknown'}),
      ),
      (r) => r.isFirst,
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<dynamic>(
    future: quote,
    builder: (context, snap) {
      final q = snap.data;
      return PopScope(
        canPop: !sent,
        child: page('Vérifier la réservation', [
          title(routeName(widget.trip)),
          Text(detail(widget.trip)),
          for (final leg in ['outbound', 'inbound'])
            for (final s in widget.offer[leg]) FlightLine([s], full: true),
          for (final person in widget.manifest['passengers'])
            ListTile(
              leading: const Icon(Icons.person_outline),
              title: Text('${person["given"]} ${person["surname"]}'),
            ),
          Text(
            '${widget.manifest["email"]} · +${widget.manifest["prefix"]} ${widget.manifest["phone"]}',
          ),
          if (snap.hasError)
            const Text(
              'Tarif non confirmé. Revenez à la recherche et actualisez les offres.',
            )
          else if (q == null)
            const LinearProgressIndicator()
          else ...[
            panel([
              if (q['changed'] == true)
                Text(
                  'Tarif modifié depuis la recherche · ${widget.offer["total"]} ${widget.offer["currency"]} auparavant',
                ),
              if (q['mpepo_fee'] != null)
                Text(
                  'Tarif fournisseur ${q["supplier_total"]} · Frais Mpepo inclus (5 %) ${q["mpepo_fee"]} ${q["currency"]}',
                ),
              title('Total vérifié · ${q["total"]} ${q["currency"]}'),
              const Text(
                'Tarif valable 3 minutes maximum. La confirmation transmet les informations à Travelport en préproduction. Aucun débit ni émission de billet.',
              ),
            ]),
            action(
              sent ? 'Création en cours…' : 'Confirmer la réservation',
              sent ? null : () => reserve(q as Json),
            ),
          ],
        ]),
      );
    },
  );
}

class PpHistory extends StatefulWidget {
  final bool inbox;
  const PpHistory({this.inbox = false, super.key});
  @override
  State<PpHistory> createState() => _PpHistoryState();
}

class _PpHistoryState extends State<PpHistory> {
  Future<dynamic> records = Api.call('$_pp/holds');
  void reload() => setState(() => records = Api.call('$_pp/holds'));
  @override
  Widget build(BuildContext context) => FutureBuilder<dynamic>(
    future: records,
    builder: (context, snap) =>
        page(widget.inbox ? 'Notifications' : 'Mes réservations', [
          if (snap.hasError)
            retry(snap.error, reload)
          else if (!snap.hasData)
            const LinearProgressIndicator()
          else
            historyContent(context, snap.data as List, widget.inbox, reload),
        ]),
  );
}

String _status(String state) => switch (state) {
  'ticketed_pp' => 'Billet émis en test',
  'ticket_pending' => 'Émission en cours',
  'payment_pending' => 'Paiement en cours',
  'held' => 'Réservation · Sans billet',
  'cancelled' => 'Réservation annulée',
  'price_changed' => 'Tarif modifié · Relancez la recherche',
  'commit_pending' => 'Confirmation en attente',
  'cancel_pending' => 'Annulation en attente',
  _ => 'État incertain · Vérifiez avant toute nouvelle réservation',
};

class PpRecord extends StatefulWidget {
  final Json initial;
  const PpRecord(this.initial, {super.key});
  @override
  State<PpRecord> createState() => _PpRecordState();
}

class _PpRecordState extends State<PpRecord> {
  late Json row = widget.initial;
  bool busy = false, uncertain = false;
  final spend = TextEditingController();
  late final Future<dynamic> balance = Api.call('account/points');

  @override
  void dispose() {
    spend.dispose();
    super.dispose();
  }

  Future<void> redeemPoints() async {
    final n = int.tryParse(spend.text.trim());
    if (busy || n == null || n <= 0) {
      note(context, 'Indiquez un nombre entier de points positif.');
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Utiliser ce crédit ?'),
        content: Text(
          'Déduire $n points (${(n / 100).toStringAsFixed(2)} USD) de ce dossier ? Une seule utilisation par réservation.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Retour'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Confirmer'),
          ),
        ],
      ),
    );
    if (!mounted || ok != true) return;
    setState(() => busy = true);
    try {
      final result = await Api.call('account/redeem', {
        'booking': row['id'],
        'points': n,
      });
      if (mounted)
        setState(
          () => row = {...row, 'redemption': result, 'total': result['due']},
        );
    } catch (e) {
      if (mounted) {
        if (e is! ApiError || e.code >= 500) setState(() => uncertain = true);
        note(
          context,
          'Crédit non confirmé. Vérifiez le dossier et le solde acquis avant cette réservation.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> refresh([bool cancel = false]) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final value = await Api.call(
        '$_pp/holds/${row["id"]}',
        null,
        cancel ? 'DELETE' : 'GET',
      );
      if (mounted)
        setState(() {
          row = value as Json;
          uncertain = false;
        });
    } catch (_) {
      if (mounted) setState(() => uncertain = true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => page('Dossier Travelport', [
    panel([
      const Icon(
        Icons.confirmation_number_outlined,
        size: 42,
        color: mpepoOrange,
      ),
      title(uncertain ? 'État non vérifié' : _status(row['status'])),
      if (row['locator'] != null) ...[
        const Text('Référence PNR'),
        SelectableText(
          row['locator'],
          style: const TextStyle(
            fontSize: 30,
            fontWeight: FontWeight.bold,
            letterSpacing: 4,
          ),
        ),
      ],
      for (final leg in ['outbound', 'inbound'])
        for (final s in row[leg] ?? []) FlightLine([s], full: true),
      if (row['adults'] != null) Text('Adultes · ${row["adults"]}'),
      for (final ticket in row['tickets'] ?? [])
        SelectableText('Billet de test · $ticket'),
      if (row['mpepo_fee'] != null)
        Text('Dont frais Mpepo (5 %) · ${row["mpepo_fee"]} ${row["currency"]}'),
      if (row['redemption'] != null)
        Text('Crédit fidélité déduit · ${row["redemption"]["credit"]} USD'),
      if (row['total'] != null) Text('${row["total"]} ${row["currency"]}'),
      const Text('Préproduction · Ne permet pas de voyager'),
    ]),
    if (busy) const LinearProgressIndicator(),
    if (!uncertain &&
        row['status'] == 'held' &&
        row['currency'] == 'USD' &&
        row['mpepo_fee'] != null &&
        row['redemption'] == null)
      FutureBuilder<dynamic>(
        future: balance,
        builder: (context, snapshot) {
          if (snapshot.hasError) return const Text('Solde indisponible');
          if (!snapshot.hasData || snapshot.data['points'] == 0)
            return const SizedBox.shrink();
          return Column(
            children: [
              Text(
                'Solde · ${snapshot.data["points"]} points. Seuls les points acquis avant ce dossier sont utilisables.',
              ),
              TextField(
                controller: spend,
                enabled: !busy,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Points à utiliser (100 = 1 USD)',
                ),
              ),
              action('Appliquer le crédit', busy ? null : redeemPoints),
            ],
          );
        },
      ),
    action('Actualiser le dossier', busy ? null : () => refresh()),
    if (!uncertain && row['status'] == 'held')
      OutlinedButton(
        onPressed: busy
            ? null
            : () async {
                final confirmed = await sheet<bool>(
                  context,
                  'Annuler cette réservation ?',
                  action(
                    'Confirmer l’annulation',
                    () => Navigator.pop(context, true),
                  ),
                );
                if (mounted && confirmed == true) await refresh(true);
              },
        child: const Text('Annuler la réservation'),
      ),
  ]);
}
