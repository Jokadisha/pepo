import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'dart:io';
import 'package:flutter/services.dart';
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mpepo/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    if (!Platform.environment.containsKey('MPEPO_PREVIEWS')) return;
    final root =
        Platform.environment['FLUTTER_ROOT'] ??
        File(
          Platform.resolvedExecutable,
        ).parent.parent.parent.parent.parent.path;
    final dir = Directory('$root/bin/cache/artifacts/material_fonts');
    final loader = FontLoader('Roboto');
    for (final font in [
      'Roboto-Regular.ttf',
      'Roboto-Medium.ttf',
      'Roboto-Bold.ttf',
    ]) {
      final file = File('${dir.path}/$font');
      if (file.existsSync())
        loader.addFont(
          file.readAsBytes().then((bytes) => ByteData.sublistView(bytes)),
        );
    }
    await loader.load();
    final icons = FontLoader('MaterialIcons');
    icons.addFont(
      File(
        '${dir.path}/MaterialIcons-Regular.otf',
      ).readAsBytes().then((bytes) => ByteData.sublistView(bytes)),
    );
    await icons.load();
  });
  Future<void> prepareImages(WidgetTester t, List<String> assets) async {
    if (!Platform.environment.containsKey('MPEPO_PREVIEWS')) return;
    await t.pumpWidget(const MaterialApp(home: Scaffold()));
    final context = t.element(find.byType(Scaffold));
    await t.runAsync(() async {
      await Future.wait([
        for (final name in assets)
          precacheImage(AssetImage('assets/$name.jpg'), context),
      ]).timeout(const Duration(seconds: 10));
    });
    await t.pump();
  }

  Future<void> capture(WidgetTester t, String name) async {
    if (!Platform.environment.containsKey('MPEPO_PREVIEWS')) return;
    final boundary = t.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('screen')),
    );
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      await Directory('build/previews').create(recursive: true);
      await File(
        'build/previews/$name.png',
      ).writeAsBytes(data!.buffer.asUint8List());
      image.dispose();
    });
  }

  testWidgets('Première ouverture et inscription privée', (t) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    t.view.physicalSize = const Size(360, 780);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await prepareImages(t, ['38']);
    const root = RepaintBoundary(key: ValueKey('screen'), child: Mpepo());
    await t.pumpWidget(root);
    await t.pump();
    expect(find.text('Mpepo'), findsOneWidget);
    await capture(t, 'ouverture');
    await t.pump(const Duration(seconds: 2));
    await t.pumpAndSettle();
    expect(find.text('Commencer le voyage'), findsOneWidget);
    await capture(t, 'bienvenue');
    await t.tap(find.text('Commencer le voyage'));
    await t.pumpAndSettle();
    expect(find.text('Se connecter'), findsOneWidget);
    expect(find.text('Code privé'), findsNothing);
    expect(find.text('8 à 16 caractères'), findsOneWidget);
    await capture(t, 'connexion');
    await t.tap(find.text('Créer un compte'));
    await t.pumpAndSettle();
    expect(find.text('Confirmer le mot de passe'), findsOneWidget);
    expect(find.text('Code privé'), findsNothing);
    expect(find.text('Recevoir mon code'), findsOneWidget);
    await capture(t, 'inscription');
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(root);
    await t.pump();
    await t.pump(const Duration(seconds: 2));
    await t.pumpAndSettle();
    expect(find.text('Commencer le voyage'), findsNothing);
    expect(find.text('Se connecter'), findsOneWidget);
  }, skip: !const bool.fromEnvironment('MPEPO_PRIVATE'));

  testWidgets('Accueil vide et navigation complète', (t) async {
    if (Platform.environment.containsKey('MPEPO_PREVIEWS')) {
      debugDisableShadows = false;
      addTearDown(() {
        debugDisableShadows = true;
      });
    }
    FlutterSecureStorage.setMockInitialValues({});
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await prepareImages(t, ['discover0', 'discover1']);
    await t.pumpWidget(
      RepaintBoundary(
        key: const ValueKey('screen'),
        child: MaterialApp(
          locale: const Locale('fr'),
          supportedLocales: const [Locale('fr')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          debugShowCheckedModeBanner: false,
          theme: const Mpepo().theme(false),
          home: const Home(),
        ),
      ),
    );
    await t.pumpAndSettle();
    for (final label in ['Accueil', 'Mes réservations', 'Offres', 'Profil']) {
      expect(find.byTooltip(label), findsOneWidget);
    }
    expect(find.byTooltip('Notifications'), findsOneWidget);
    expect(find.text('FIH'), findsNothing);
    for (final text in [
      'Ville de départ',
      'Ville d’arrivée',
      'Aller simple',
      'Aller-retour',
      'Multiville',
      'Découverte',
      'Points Mpepo',
    ]) {
      expect(find.text(text), findsOneWidget);
    }
    expect(find.text('Préproduction'), findsNothing);
    await capture(t, 'accueil');
    await t.ensureVisible(find.text('Points Mpepo'));
    await t.pumpAndSettle();
    await capture(t, 'decouverte');
    await t.ensureVisible(find.text('Réserver un vol'));
    await t.pumpAndSettle();
    await t.tap(find.text('1 adulte'));
    await t.pumpAndSettle();
    await capture(t, 'passagers');
    await t.tap(find.byTooltip('Ajouter · Adultes'));
    await t.pumpAndSettle();
    await t.tap(find.text('Confirmer'));
    await t.pumpAndSettle();
    expect(find.text('2 adultes'), findsOneWidget);
    await t.tap(find.byTooltip('Menu'));
    await t.pumpAndSettle();
    expect(find.text('Aide'), findsOneWidget);
    await capture(t, 'menu');
    await t.tap(find.text('Accueil'));
    await t.pumpAndSettle();
    await t.tap(find.text('Choisir'));
    await t.pumpAndSettle();
    expect(find.text('Date de départ'), findsOneWidget);
    await capture(t, 'calendrier');
    await t.tap(find.text('Sélectionner'));
    await t.pumpAndSettle();
    expect(find.text('Choisir'), findsNothing);
    await t.tap(find.byTooltip('Profil'));
    await t.pumpAndSettle();
    await capture(t, 'profil');
  });

  testWidgets('Deux passagers sans données préremplies', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      RepaintBoundary(
        key: const ValueKey('screen'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: const Mpepo().theme(false),
          home: const Checkout({
            'origin': 'FIH',
            'destination': 'FBM',
            'adults': 2,
            'departure': '2030-01-01',
          }, {}),
        ),
      ),
    );
    await t.pumpAndSettle();
    await capture(t, 'voyageurs');
    expect(find.byType(TextFormField), findsNWidgets(7));
    for (final field in t.widgetList<TextField>(find.byType(TextField))) {
      expect(field.controller!.text, isEmpty);
    }
    await t.ensureVisible(find.text('Vérifier le prix'));
    await t.tap(find.text('Vérifier le prix'));
    await t.pumpAndSettle();
    expect(find.textContaining('Prénoms requis'), findsNWidgets(2));
  });

  testWidgets('Aucune notification inventée en l’absence d’événements', (
    t,
  ) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => historyContent(
              context,
              [
                {'status': 'held'},
              ],
              true,
              () {},
            ),
          ),
        ),
      ),
    );
    expect(find.text('Aucune notification'), findsOneWidget);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => historyContent(
              context,
              [
                {
                  'locator': 'PP1234',
                  'events': [
                    {'status': 'cancelled', 'at': '2026-01-01T12:00:00Z'},
                  ],
                },
              ],
              true,
              () {},
            ),
          ),
        ),
      ),
    );
    expect(find.text('Réservation annulée'), findsOneWidget);
    expect(find.text('PNR · PP1234'), findsOneWidget);
  });
}
