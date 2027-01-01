part of '../../main.dart';

class Profile extends StatefulWidget {
  const Profile({super.key});
  @override
  State<Profile> createState() => _ProfileState();
}

class _ProfileState extends State<Profile> {
  final name = TextEditingController();
  final email = TextEditingController();
  bool ready = false;
  bool updatingPush = false;
  static const pushApp = String.fromEnvironment('MPEPO_FCM_APP_ID');
  Future<void> push(bool subscribe) async {
    setState(() => updatingPush = true);
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: const FirebaseOptions(
            appId: pushApp,
            projectId: String.fromEnvironment('MPEPO_FCM_PROJECT'),
            messagingSenderId: String.fromEnvironment('MPEPO_FCM_SENDER'),
            apiKey: String.fromEnvironment('MPEPO_FCM_API_KEY'),
          ),
        );
      }
      final messaging = FirebaseMessaging.instance;
      if (subscribe) {
        final permission = await messaging.requestPermission();
        if (permission.authorizationStatus != AuthorizationStatus.authorized) {
          if (mounted)
            note(
              context,
              'Autorisez les notifications dans les réglages du téléphone.',
            );
          return;
        }
        await messaging.subscribeToTopic('mpepo_pp_news');
      } else {
        await messaging.unsubscribeFromTopic('mpepo_pp_news');
      }
      if (mounted)
        note(
          context,
          subscribe
              ? 'Actualités activées sur cet appareil.'
              : 'Abonnement désactivé.',
        );
    } catch (_) {
      if (mounted)
        note(context, 'Impossible de mettre à jour les notifications.');
    } finally {
      if (mounted) setState(() => updatingPush = false);
    }
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final value = await localVault.read(key: localKey('profile'));
      if (!mounted) return;
      if (value != null) {
        final data = jsonDecode(value);
        name.text = data['name'];
        email.text = data['email'];
      }
      setState(() => ready = true);
    } catch (_) {
      if (mounted) note(context, 'Profil local indisponible.');
    }
  }

  @override
  void dispose() {
    name.dispose();
    email.dispose();
    super.dispose();
  }

  Future<void> edit() async {
    final previous = [name.text, email.text];
    final save = await go<bool>(
      context,
      page('Informations personnelles', [
        const Center(
          child: CircleAvatar(radius: 30, child: Icon(Icons.person, size: 32)),
        ),
        Center(child: title(name.text.trim().isEmpty ? 'Bonjour' : name.text)),
        const SizedBox(height: 18),
        TextField(
          controller: name,
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.badge_outlined),
            labelText: 'Nom complet',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: email,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.mail_outline),
            labelText: 'Adresse e-mail',
          ),
        ),
        const Text('Ces informations restent sur le téléphone.'),
        action('Enregistrer', () => Navigator.pop(context, true)),
      ]),
    );
    if (!mounted) return;
    if (save == true) {
      try {
        await localVault.write(
          key: localKey('profile'),
          value: jsonEncode({
            'name': name.text.trim(),
            'email': email.text.trim(),
          }),
        );
        if (mounted) setState(() {});
        return;
      } catch (_) {
        if (!mounted) return;
        note(context, 'Enregistrement impossible.');
      }
    }
    name.text = previous.first;
    email.text = previous.last;
  }

  Widget link(IconData icon, String label, Widget screen) => ListTile(
    leading: Icon(icon),
    title: Text(label),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => go(context, screen),
  );

  @override
  Widget build(BuildContext context) => page('Profil', [
    Card(
      color: mpepoOrange,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 22),
        child: ListTile(
          leading: const CircleAvatar(child: Icon(Icons.person_outline)),
          title: Text(
            name.text.trim().isEmpty ? 'Mon profil' : name.text,
            style: const TextStyle(color: Colors.white),
          ),
          subtitle: Text(
            email.text.trim().isEmpty
                ? 'Modifier mes informations'
                : email.text,
            style: const TextStyle(color: Colors.white),
          ),
          trailing: const Icon(Icons.edit_outlined, color: Colors.white),
          onTap: ready ? edit : null,
        ),
      ),
    ),
    panel([
      link(
        Icons.confirmation_number_outlined,
        'Mes réservations',
        const PpHistory(),
      ),
      link(Icons.notifications_none, 'Notifications', const Inbox()),
      if (pushApp.isNotEmpty && Api.autonomous)
        ListTile(
          title: const Text('Actualités sur cet appareil'),
          subtitle: const Text(
            'Notifications publiques, même après déconnexion',
          ),
          onTap: updatingPush
              ? null
              : () async {
                  final answer = await sheet<bool>(
                    context,
                    'Notifications publiques',
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        action('Activer', () => Navigator.pop(context, true)),
                        OutlinedButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: const Text('Désactiver'),
                        ),
                      ],
                    ),
                  );
                  if (answer != null && mounted) await push(answer);
                },
        ),
      link(Icons.badge_outlined, 'Mes documents', const Documents()),
      link(Icons.headset_mic_outlined, 'Assistance', const Help()),
    ]),
    OutlinedButton(
      onPressed: () async {
        if (Api.autonomous) {
          try {
            await Api.call('account/logout', {});
          } catch (_) {
            if (context.mounted)
              note(context, 'Session fermée sur cet appareil uniquement.');
          }
          await Api.vault.delete(key: Api.sessionKey);
          Api.session = null;
          Api.uid = '';
        }
        if (Api.firebase) await FirebaseAuth.instance.signOut();
        if (context.mounted)
          Navigator.of(context).pushAndRemoveUntil(
            MaterialPageRoute(builder: (_) => const Start()),
            (_) => false,
          );
      },
      child: const Text('Déconnexion'),
    ),
  ]);
}

const localVault = FlutterSecureStorage();
String localKey(String key) =>
    'mpepo.travelport.${Api.firebase ? FirebaseAuth.instance.currentUser!.uid : Api.base}.${Api.uid}.$key';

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
        'Aperçu du document',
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
      'Stockage local, sans envoi. La caméra ou la galerie peut conserver une autre copie.',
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
