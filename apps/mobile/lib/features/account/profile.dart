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
    if (ok != true) return;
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
                (d, _) => page('Mes avantages', [
                  title('${d["points"]} points'),
                  const Text(
                    '1 point fictif par dollar confirmé. Les points sont retirés en cas d’annulation. Aucun avantage monétaire.',
                  ),
                ]),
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
          onTap: () => sheet<void>(
            context,
            'Inviter un proche',
            Column(
              children: [
                const Text(
                  'Le programme de parrainage est en préparation. Vous pouvez copier cette invitation sans prime.',
                ),
                TextButton(
                  onPressed: () async {
                    await Clipboard.setData(
                      const ClipboardData(
                        text:
                            'Découvre Mpepo et préparons notre prochain voyage ensemble !',
                      ),
                    );
                    if (context.mounted) Navigator.pop(context);
                  },
                  child: const Text('Copier l’invitation'),
                ),
              ],
            ),
          ),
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

class Documents extends StatefulWidget {
  const Documents({super.key});
  @override
  State<Documents> createState() => _DocumentsState();
}

class _DocumentsState extends State<Documents> {
  Uint8List? preview;
  Future<void> pick(ImageSource source) async {
    try {
      final file = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1000,
        maxHeight: 1300,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (mounted) setState(() => preview = bytes);
    } catch (_) {
      if (mounted) note(context, 'Appareil photo ou galerie indisponible.');
    }
  }

  @override
  Widget build(BuildContext context) => page('Documents de voyage', [
    const Text(
      'Aperçu local uniquement. Utilisez un document fictif. Aucun envoi au serveur. L’appareil peut conserver une copie temporaire.',
    ),
    if (preview != null) ...[
      Image.memory(preview!, height: 280),
      TextButton(
        onPressed: () => setState(() => preview = null),
        child: const Text('Retirer l’aperçu'),
      ),
    ],
    const SizedBox(height: 22),
    action('Photographier', () => pick(ImageSource.camera)),
    OutlinedButton(
      onPressed: () => pick(ImageSource.gallery),
      child: const Text('Ouvrir la galerie'),
    ),
  ]);
}
