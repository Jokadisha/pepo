import 'package:flutter_test/flutter_test.dart';
import 'package:mpepo/main.dart';

void main() {
  testWidgets('Aller-retour et voyages', (tester) async {
    await tester.pumpWidget(const Mpepo());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aller-retour'));
    await tester.pumpAndSettle();
    expect(find.text('Retour'), findsOneWidget);
    await tester.tap(find.byTooltip('Inverser'));
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.text('FBM')).dx,
        lessThan(tester.getCenter(find.text('FIH')).dx));
    await tester.tap(find.text('Mes voyages'));
    await tester.pumpAndSettle();
    expect(find.text('Simulations de cette session'), findsOneWidget);
  });
}
