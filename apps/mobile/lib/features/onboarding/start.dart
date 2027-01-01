part of '../../main.dart';

class Start extends StatefulWidget {
  const Start({super.key});
  @override
  State<Start> createState() => _StartState();
}

class _StartState extends State<Start> {
  int step = -1;
  bool failed = false;
  @override
  void initState() {
    super.initState();
    init();
  }

  Future<void> init() async {
    try {
      if (Api.firebase && Firebase.apps.isEmpty) await Firebase.initializeApp();
      final prefs = await SharedPreferences.getInstance();
      dark.value = false;
      await Future<void>.delayed(const Duration(milliseconds: 1350));
      if (mounted)
        setState(
          () => step = Api.firebase && FirebaseAuth.instance.currentUser != null
              ? 4
              : prefs.getBool('onboarding.travelport.v1') == true
              ? 3
              : 0,
        );
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  void enter() {
    SharedPreferences.getInstance().then(
      (p) => p.setBool('onboarding.travelport.v1', true),
    );
    setState(() => step = Api.autonomous || step < 3 ? 3 : 4);
  }

  @override
  Widget build(BuildContext context) {
    if (failed)
      return page('Configuration', [
        const Text('Vérifiez la configuration Firebase et le stockage local.'),
        action('Réessayer', () {
          setState(() => failed = false);
          init();
        }),
      ]);
    if (step == 4) return const Home();
    if (step == 3 && Api.autonomous) return const PrivateHome();
    if (step == 3) return Welcome(enter);
    return Scaffold(
      backgroundColor: mpepoOrange,
      body: SafeArea(
        child: Stack(
          children: [
            const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.flight, size: 90, color: Colors.white),
                  Text(
                    'Mpepo',
                    style: TextStyle(
                      fontSize: 40,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
            if (step >= 0)
              Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 48),
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: mpepoOrange,
                    ),
                    onPressed: enter,
                    child: const Text('Commencer le voyage'),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class Welcome extends StatefulWidget {
  final VoidCallback enter;
  const Welcome(this.enter, {super.key});
  @override
  State<Welcome> createState() => _WelcomeState();
}

class _WelcomeState extends State<Welcome> {
  String email = '', password = '', error = '';
  bool signup = false, busy = false, hidden = true;
  Future<void> oauth(AuthProvider provider) async {
    setState(() {
      busy = true;
      error = '';
    });
    try {
      await FirebaseAuth.instance.signInWithProvider(provider);
      if (mounted) widget.enter();
    } catch (_) {
      if (mounted)
        setState(
          () => error = 'Connexion interrompue ou fournisseur indisponible.',
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> submit({bool reset = false}) async {
    if (!email.contains('@') ||
        (!reset && (password.runes.length < 8 || password.runes.length > 16))) {
      setState(() => error = 'Vérifiez votre e-mail et votre mot de passe.');
      return;
    }
    setState(() {
      busy = true;
      error = '';
    });
    try {
      final auth = FirebaseAuth.instance;
      if (reset) {
        await auth.sendPasswordResetEmail(email: email);
        if (mounted) note(context, 'Consultez votre messagerie.');
      } else {
        if (signup) {
          await auth.createUserWithEmailAndPassword(
            email: email,
            password: password,
          );
        } else {
          await auth.signInWithEmailAndPassword(
            email: email,
            password: password,
          );
        }
        if (mounted) widget.enter();
      }
    } catch (_) {
      if (mounted)
        setState(
          () => error =
              'Opération impossible. Vérifiez vos informations et votre connexion.',
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => page('Mpepo', [
    const SizedBox(height: 40),
    const Icon(Icons.travel_explore, size: 100, color: mpepoOrange),
    title(signup ? 'Créer un compte' : 'Bienvenue à bord'),
    if (!Api.firebase) ...[
      action('Continuer', widget.enter),
    ] else ...[
      if (const bool.fromEnvironment('GOOGLE_LOGIN'))
        OutlinedButton(
          onPressed: busy ? null : () => oauth(GoogleAuthProvider()),
          child: const Text('Continuer avec Google'),
        ),
      if (const bool.fromEnvironment('APPLE_LOGIN'))
        OutlinedButton(
          onPressed: busy ? null : () => oauth(AppleAuthProvider()),
          child: const Text('Continuer avec Apple'),
        ),
      const SizedBox(height: 12),
      TextField(
        keyboardType: TextInputType.emailAddress,
        onChanged: (v) => email = v.trim(),
        decoration: const InputDecoration(labelText: 'Adresse e-mail'),
      ),
      const SizedBox(height: 14),
      TextField(
        obscureText: hidden,
        onChanged: (v) => password = v,
        decoration: InputDecoration(
          labelText: 'Mot de passe',
          suffixIcon: IconButton(
            onPressed: () => setState(() => hidden = !hidden),
            icon: Icon(hidden ? Icons.visibility : Icons.visibility_off),
          ),
        ),
      ),
      if (error.isNotEmpty)
        Text(
          error,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      TextButton(
        onPressed: busy ? null : () => submit(reset: true),
        child: const Text('Mot de passe oublié ?'),
      ),
      action(
        signup ? 'Créer mon compte' : 'Connexion',
        busy ? null : () => submit(),
      ),
      TextButton(
        onPressed: busy ? null : () => setState(() => signup = !signup),
        child: Text(signup ? 'Déjà inscrit ?' : 'Créer mon compte'),
      ),
    ],
  ]);
}
