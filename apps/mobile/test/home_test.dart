import 'dart:io';
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mpepo/main.dart';

void main() {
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
    await tap(t, find.text('Passer'));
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
      await tap(t, find.byIcon(Icons.add));
      await tap(t, find.text('Confirmer'));
      expect(find.text('2 adultes'), findsOneWidget);
      await tap(t, find.text('Multiville'));
      expect(find.text('Trajet 2'), findsOneWidget);
    });
  }
}
