import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:mpepo/core/api.dart';
import 'dart:io';
import 'package:flutter/services.dart';
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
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
  Future<void> start(
    WidgetTester t, {
    bool seen = true,
    bool night = false,
  }) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({'seen': seen, 'dark': night});
    if (Api.offline) FlutterSecureStorage.setMockInitialValues({});
    await t.pumpWidget(
      const RepaintBoundary(key: ValueKey('screen'), child: Mpepo()),
    );
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.tap(f);
    await t.pumpAndSettle();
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

  testWidgets('Découverte puis assistance locale', (t) async {
    await start(t, seen: false);
    for (int i = 0; i < 3; i++) {
      final ctx = t.element(find.byType(Start));
      await t.runAsync(() async {
        await precacheImage(AssetImage('assets/${38 + i}.jpg'), ctx);
      });
      await t.pumpAndSettle();
      await capture(t, 'intro$i');
      await tap(t, find.text(i == 2 ? 'Commencer' : 'Suivant'));
    }
    await tap(t, find.text('Explorer en mode test'));
    await tap(t, find.text('Aide'));
    await tap(t, find.text('Paiement en attente'));
    expect(find.textContaining('15 minutes'), findsOneWidget);
  });
  for (final night in [false, true]) {
    testWidgets('Recherche et passagers, sombre=$night', (t) async {
      await start(t, night: night);
      await tap(t, find.text('Explorer en mode test'));
      await capture(t, night ? 'dark' : 'light');
      await tap(t, find.text('A/R'));
      expect(find.text('Retour'), findsOneWidget);
      await tap(t, find.byTooltip('Inverser'));
      expect(
        t.getCenter(find.text('FBM')).dx,
        lessThan(t.getCenter(find.text('FIH')).dx),
      );
      await tap(t, find.text('1 adulte'));
      if (night) await capture(t, 'passengers');
      await tap(t, find.byTooltip('Ajouter · Adultes'));
      await tap(t, find.text('Confirmer'));
      expect(find.text('2 adultes'), findsOneWidget);
      await tap(t, find.text('Multiville'));
      expect(find.text('Trajet 2'), findsOneWidget);
    });
  }
  if (Api.offline) {
    testWidgets('Recherche, siège, paiement et annulation', (t) async {
      FlutterSecureStorage.setMockInitialValues({});
      await start(t);
      await tap(t, find.text('Explorer en mode test'));
      await tap(t, find.text('Rechercher un vol'));
      await capture(t, 'results');
      await tap(t, find.textContaining('08:15').first);
      await tap(t, find.text('Choisir ce vol'));
      await t.enterText(find.byType(TextFormField).first, 'Aline');
      await t.enterText(find.byType(TextFormField).last, 'Demo');
      await tap(t, find.text('Choisir un siège'));
      await capture(t, 'seats');
      await tap(t, find.text('2C'));
      await t.scrollUntilVisible(
        find.textContaining('Continuer ·'),
        240,
        scrollable: find.byType(Scrollable).first,
      );
      await tap(t, find.textContaining('Continuer ·'));
      await tap(t, find.text('M-Pesa'));
      await capture(t, 'payment');
      await tap(t, find.text('Simuler le paiement'));
      await tap(t, find.text('Voir le dossier'));
      expect(find.textContaining('Siège 2C'), findsOneWidget);
      await capture(t, 'ticket');
      await tap(t, find.text('Annuler le voyage'));
      await tap(t, find.text('Confirmer l’annulation'));
      expect(find.text('Remboursement simulé'), findsOneWidget);
      final points = await Api.call('me/rewards');
      expect(points['points'], 0);
    });
    testWidgets('Billets en attente et fidélité', (t) async {
      await start(t);
      await tap(t, find.text('Explorer en mode test'));
      await tap(t, find.text('Billets'));
      await tap(t, find.text('À payer'));
      expect(find.textContaining('Aucun dossier'), findsOneWidget);
      await tap(t, find.text('Profil'));
      await capture(t, 'profile');
      await tap(t, find.text('Points Mpepo'));
      expect(find.text('0 points'), findsOneWidget);
    });
    test('Tarif multiville famille simulé', () {
      final rows = Demo.offers({
        'legs': [
          {'origin': 'FIH', 'destination': 'FBM'},
          {'origin': 'FBM', 'destination': 'NBO'},
        ],
        'adults': 1,
        'children': 1,
        'infants': 1,
      });
      expect(rows.first['total'], 962);
    });
  }
}
