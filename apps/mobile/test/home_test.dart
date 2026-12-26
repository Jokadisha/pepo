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

  testWidgets('Accueil vide et navigation complète', (t) async {
    FlutterSecureStorage.setMockInitialValues({});
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(RepaintBoundary(key: const ValueKey('screen'),
      child: MaterialApp(theme: const Mpepo().theme(false), home: const Home())));
    await t.pumpAndSettle();
    for (final label in ['Accueil', 'Billets', 'Aide', 'Profil']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.byTooltip('Notifications'), findsOneWidget);
    expect(find.text('FIH'), findsNothing);
    await capture(t, 'accueil');
    await t.tap(find.text('1 adulte'));
    await t.pumpAndSettle();
    await capture(t, 'passagers');
    await t.tap(find.byTooltip('Ajouter · Adultes'));
    await t.pumpAndSettle();
    await t.tap(find.text('Confirmer'));
    await t.pumpAndSettle();
    expect(find.text('2 adultes'), findsOneWidget);
    await t.tap(find.text('Profil'));
    await t.pumpAndSettle();
    await capture(t, 'profil');
  });

  testWidgets('Deux passagers sans données préremplies', (t) async {
    await t.pumpWidget(const MaterialApp(home: Checkout({
      'origin':'FIH','destination':'FBM','adults':2,'departure':'2030-01-01'
    }, {})));
    await t.pumpAndSettle();
    expect(find.byType(TextFormField), findsNWidgets(7));
    for (final field in t.widgetList<TextField>(find.byType(TextField))) {
      expect(field.controller!.text, isEmpty);
    }
    await t.ensureVisible(find.text('Vérifier le prix'));
    await t.tap(find.text('Vérifier le prix'));
    await t.pumpAndSettle();
    expect(find.textContaining('Prénoms requis'), findsNWidgets(2));
  });
}
