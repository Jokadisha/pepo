import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mpepo/main.dart';

void main() {
  testWidgets(
    'Travelport receipt distinguishes held, cancelled and uncertain results',
    (tester) async {
      for (final status in ['held', 'cancelled', 'unknown']) {
        await tester.pumpWidget(
          MaterialApp(
            home: PpRecord({
              'id': 'test',
              'status': status,
              if (status != 'unknown') 'locator': 'PP1234',
              'total': '270',
              'currency': 'USD',
              'outbound': [
                {
                  'origin': 'FIH',
                  'destination': 'FBM',
                  'flight': 'XX1',
                  'depart': '2027-02-01T10:00',
                  'arrive': '2027-02-01T12:00',
                },
              ],
            }, key: ValueKey(status)),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('PP1234'),
          status == 'unknown' ? findsNothing : findsOneWidget,
        );
        await tester.drag(find.byType(ListView).first, const Offset(0, -480));
        await tester.pumpAndSettle();
        expect(
          find.text('Annuler la réservation'),
          status == 'held' ? findsOneWidget : findsNothing,
        );
        expect(find.textContaining('Ne permet pas de voyager'), findsOneWidget);
      }
    },
  );
}
