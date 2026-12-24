part of '../../main.dart';

class Profile extends StatelessWidget {
  const Profile({super.key});
  Future<void> edit(
    BuildContext context,
    Json profile,
    VoidCallback refresh,
  ) async {
    String name = profile['display_name'] ?? '', phone = profile['phone'] ?? '';
    final ok = await sheet<bool>(
      context,
      'Informations du profil',
      Column(
        children: [
          TextFormField(
            initialValue: name,
            decoration: const InputDecoration(labelText: 'Nom affiché'),
            onChanged: (v) => name = v.trim(),
            maxLength: 80,
          ),
          TextFormField(
            initialValue: phone,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(
              labelText: 'Téléphone facultatif (+243…)',
            ),
            onChanged: (v) => phone = v.trim(),
          ),
          const SizedBox(height: 16),
          action('Enregistrer', () => Navigator.pop(context, true)),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    if (name.isEmpty ||
        phone.isNotEmpty && !RegExp(r'^\+[1-9][0-9]{7,14}$').hasMatch(phone)) {
      note(
        context,
        'Indiquez un nom et, si besoin, un téléphone au format +243…',
      );
      return;
    }
    try {
      await Api.call('me', {
        ...profile,
        'display_name': name,
        'phone': phone.isEmpty ? null : phone,
      }, 'PUT');
      refresh();
    } catch (e) {
      if (context.mounted) note(context, errorText(e));
    }
  }

  Future<void> invite(BuildContext context) async {
    final codeKey = localKey('invitation');
    try {
      final code =
          await localVault.read(key: codeKey) ??
          'MP-${const Uuid().v4().substring(0, 8).toUpperCase()}';
      await localVault.write(key: codeKey, value: code);
      if (!context.mounted) return;
      await sheet<void>(
        context,
        'Inviter un proche',
        Column(
          children: [
            const Icon(Icons.card_giftcard, size: 64, color: purple),
            title(code),
            const Text(
              'Code de démonstration sur cet appareil. Aucun crédit de parrainage réel.',
            ),
            action('Copier mon invitation', () async {
              await Clipboard.setData(
                ClipboardData(
                  text: 'Découvre Mpepo avec mon code de démonstration $code.',
                ),
              );
              if (context.mounted) Navigator.pop(context);
            }),
          ],
        ),
      );
    } catch (_) {
      if (context.mounted) note(context, 'Invitation indisponible.');
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      title('Mon profil'),
      SizedBox(
        height: 120,
        child: Remote('me', (data, refresh) {
          final p = (data['profile'] as Json?) ?? {};
          return Center(
            child: ListTile(
              leading: const CircleAvatar(child: Icon(Icons.person)),
              title: Text(p['display_name'] ?? 'Voyageur'),
              subtitle: const Text('Modifier mon profil'),
              onTap: () => edit(context, p, refresh),
              trailing: const Icon(Icons.edit_outlined),
            ),
          );
        }),
      ),
      panel([
        ListTile(
          leading: const Icon(Icons.stars_outlined),
          title: const Text('Points Mpepo'),
          onTap: () => go(
            context,
            Scaffold(
              appBar: AppBar(title: const Text('Fidélité')),
              body: Remote(
                'me/rewards',
                (d, _) => ListView(
                  padding: const EdgeInsets.all(18),
                  children: [
                    const Icon(
                      Icons.workspace_premium,
                      size: 76,
                      color: purple,
                    ),
                    title('${d["points"]} points'),
                    LinearProgressIndicator(
                      value: ((d['points'] as int) % 1000) / 1000,
                    ),
                    Text(
                      'Palier ${(d["points"] as int) ~/ 1000 + 1} · ${1000 - (d["points"] as int) % 1000} points avant le suivant',
                    ),
                    const Text(
                      '1 point fictif par dollar confirmé. Les points sont retirés en cas d’annulation. Aucun avantage monétaire.',
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.badge_outlined),
          title: const Text('Documents de voyage'),
          onTap: () => go(context, const Documents()),
        ),
        ListTile(
          leading: const Icon(Icons.people_outline),
          title: const Text('Inviter un proche'),
          onTap: () => invite(context),
        ),
        ListTile(
          leading: const Icon(Icons.receipt_long_outlined),
          title: const Text('Transactions'),
          onTap: () => go(context, const Transactions()),
        ),
        ListTile(
          leading: const Icon(Icons.support_agent),
          title: const Text('Assistance'),
          onTap: () => go(context, const Help()),
        ),
        SwitchListTile(
          title: const Text('Mode sombre'),
          value: dark.value,
          onChanged: (v) async {
            dark.value = v;
            final prefs = await SharedPreferences.getInstance();
            await prefs.setBool('dark', v);
          },
        ),
      ]),
      if (Api.offline)
        TextButton(
          onPressed: () async {
            final yes = await sheet<bool>(
              context,
              'Supprimer les données de test ?',
              action(
                'Effacer dossiers, profil et documents',
                () => Navigator.pop(context, true),
              ),
            );
            if (yes != true) return;
            try {
              await Api.call('reset-demo');
              for (final key in [
                ...documentTypes.keys,
                'invitation',
                'recent',
              ]) {
                await localVault.delete(key: localKey(key));
              }
              if (context.mounted)
                Navigator.pushAndRemoveUntil(
                  context,
                  MaterialPageRoute(builder: (_) => const Start()),
                  (_) => false,
                );
            } catch (_) {
              if (context.mounted)
                note(context, 'Effacement incomplet. Réessayez.');
            }
          },
          child: const Text('Réinitialiser la démo'),
        ),
      if (Api.firebase)
        OutlinedButton(
          onPressed: () async {
            await FirebaseAuth.instance.signOut();
            if (context.mounted)
              Navigator.pushAndRemoveUntil(
                context,
                MaterialPageRoute(builder: (_) => const Start()),
                (_) => false,
              );
          },
          child: const Text('Déconnexion'),
        ),
    ],
  );
}

const localVault = FlutterSecureStorage();
String localKey(String key) {
  final scope = Api.firebase
      ? FirebaseAuth.instance.currentUser!.uid
      : Api.offline
      ? 'offline'
      : 'local';
  return 'mpepo.${base64Url.encode(utf8.encode(scope))}.$key';
}

const documentTypes = {
  'passport': 'Passeport',
  'identity': 'Carte d’identité',
  'permit': 'Permis',
};

class Documents extends StatefulWidget {
  const Documents({super.key});
  @override
  State<Documents> createState() => _DocumentsState();
}

class _DocumentsState extends State<Documents> {
  final files = <String, Uint8List>{};
  bool loading = true;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      for (final key in documentTypes.keys) {
        final raw = await localVault.read(key: localKey(key));
        if (raw != null) files[key] = base64Decode(raw);
      }
    } catch (_) {
      if (mounted) note(context, 'Lecture des documents indisponible.');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> edit(String key) async {
    final source = await sheet<String>(
      context,
      documentTypes[key]!,
      Column(
        children: [
          if (files[key] != null) Image.memory(files[key]!, height: 240),
          for (final choice in {
            'camera': 'Photographier',
            'gallery': 'Choisir une image',
            if (files[key] != null) 'remove': 'Supprimer de cet appareil',
          }.entries)
            ListTile(
              title: Text(choice.value),
              onTap: () => Navigator.pop(context, choice.key),
            ),
        ],
      ),
    );
    if (!mounted || source == null) return;
    setState(() => loading = true);
    try {
      if (source == 'remove') {
        final yes = await sheet<bool>(
          context,
          'Supprimer ce document ?',
          action('Supprimer', () => Navigator.pop(context, true)),
        );
        if (yes == true) {
          await localVault.delete(key: localKey(key));
          files.remove(key);
        }
        return;
      }
      final file = await ImagePicker().pickImage(
        source: source == 'camera' ? ImageSource.camera : ImageSource.gallery,
        maxWidth: 960,
        maxHeight: 1100,
        imageQuality: 72,
        requestFullMetadata: false,
      );
      if (file == null || !mounted) return;
      if (await file.length() > 500000) {
        if (mounted) note(context, 'Image trop volumineuse (500 Ko maximum).');
        return;
      }
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      final yes = await sheet<bool>(
        context,
        'Aperçu du document fictif',
        Column(
          children: [
            Image.memory(bytes, height: 260),
            action(
              files[key] == null
                  ? 'Enregistrer sur cet appareil'
                  : 'Remplacer la copie locale',
              () => Navigator.pop(context, true),
            ),
          ],
        ),
      );
      if (yes == true && mounted) {
        await localVault.write(key: localKey(key), value: base64Encode(bytes));
        files[key] = bytes;
      }
    } catch (_) {
      if (mounted) note(context, 'Accès à la photo ou au stockage impossible.');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => page('Documents de voyage', [
    const Text(
      'Documents fictifs uniquement. Stockage local, sans envoi. La caméra ou la galerie peut conserver une autre copie.',
    ),
    if (loading) const LinearProgressIndicator(),
    for (final item in documentTypes.entries)
      Card(
        child: ListTile(
          leading: const Icon(Icons.badge_outlined),
          title: Text(item.value),
          subtitle: Text(
            files.containsKey(item.key)
                ? 'Enregistré sur cet appareil'
                : 'Ajouter un document',
          ),
          trailing: Icon(
            files.containsKey(item.key) ? Icons.visibility_outlined : Icons.add,
          ),
          onTap: loading ? null : () => edit(item.key),
        ),
      ),
  ]);
}
