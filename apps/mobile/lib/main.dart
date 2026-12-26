import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:url_launcher/url_launcher.dart';
import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:image_picker/image_picker.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'core/api.dart';

part 'features/onboarding/start.dart';
part 'features/search/home.dart';
part 'features/bookings/results.dart';
part 'features/bookings/pp.dart';
part 'features/bookings/checkout.dart';
part 'features/tickets/tickets.dart';
part 'features/account/profile.dart';
part 'features/help/help.dart';

void main() => runApp(const Mpepo());
final dark = ValueNotifier(false);
const purple = Color(0xff8000f5);
const cities = {
  'FIH': 'Kinshasa',
  'FBM': 'Lubumbashi',
  'FKI': 'Kisangani',
  'KGL': 'Kigali',
  'NBO': 'Nairobi',
  'JNB': 'Johannesburg',
  'ADD': 'Addis-Abeba',
  'ABJ': 'Abidjan',
};
String iso(DateTime d) => d.toIso8601String().split('T').first;
String dateText(String d) => d.split('-').reversed.join('/');
String cabinName(Json trip) =>
    trip['cabin'] == 'Business' ? 'Affaires' : 'Économie';
int countPeople(Json t) =>
    (t['adults'] ?? 1) + (t['children'] ?? 0) + (t['infants'] ?? 0);
String routeName(Json trip) {
  if (trip['legs'] == null)
    return '${trip["origin"]}   –   ${trip["destination"]}';
  return (trip['legs'] as List)
      .map((e) => '${e["origin"]}–${e["destination"]}')
      .join(' · ');
}

String detail(Json t) => [
  dateText(t['departure']) +
      (t['inbound'] == null ? '' : ' – ${dateText(t["inbound"])}'),
  '${t["adults"]} adulte${t["adults"] > 1 ? "s" : ""}',
  if ((t['children'] ?? 0) > 0)
    '${t["children"]} enfant${t["children"] > 1 ? "s" : ""}',
  if ((t['infants'] ?? 0) > 0)
    '${t["infants"]} bébé${t["infants"] > 1 ? "s" : ""}',
  cabinName(t),
].join(' · ');
List<Widget> itinerary(Json trip, Json offer) => [
  for (final leg in trip['legs'] ?? [trip])
    ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.flight_takeoff),
      title: Text(routeName(leg)),
      subtitle: Text('${dateText(leg["departure"])} · ${offer["outbound"]}'),
    ),
  if (trip['inbound'] != null)
    ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.flight_land),
      title: Text('${trip["destination"]} – ${trip["origin"]}'),
      subtitle: Text('${dateText(trip["inbound"])} · ${offer["returning"]}'),
    ),
];
Future<T?> go<T>(BuildContext c, Widget page) =>
    Navigator.push<T>(c, MaterialPageRoute<T>(builder: (_) => page));
void note(BuildContext c, String msg) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(msg)));
String errorText(Object? e) => switch (e) {
  ApiError(code: 409) => 'Dossier expiré ou modifié. Actualisez vos billets.',
  ApiError(code: 422) => 'Vérifiez les informations saisies.',
  ApiError(code: 401) => 'Session expirée. Reconnectez-vous.',
  ApiError(code: 503) =>
    'Service indisponible. Vérifiez la configuration du serveur.',
  ApiError(code: 429) => 'Trop de recherches. Patientez une minute.',
  _ => 'Connexion impossible. Vérifiez le serveur et réessayez.',
};
Widget title(String s) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 14),
  child: Text(
    s,
    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 19),
  ),
);
Widget action(String s, VoidCallback? tap) => SizedBox(
  width: double.infinity,
  child: FilledButton(onPressed: tap, child: Text(s)),
);
Widget panel(List<Widget> items) => Card(
  margin: const EdgeInsets.symmetric(vertical: 8),
  child: Padding(
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: items,
    ),
  ),
);
Widget page(String label, List<Widget> children) => Scaffold(
  appBar: AppBar(title: Text(label)),
  body: SafeArea(
    child: ListView(padding: const EdgeInsets.all(18), children: children),
  ),
);
Future<T?> sheet<T>(BuildContext c, String label, Widget child) =>
    showModalBottomSheet<T>(
      context: c,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          24 + MediaQuery.viewInsetsOf(ctx).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [title(label), child],
        ),
      ),
    );

class Mpepo extends StatelessWidget {
  const Mpepo({super.key});
  ThemeData theme(bool night) {
    final scheme = ColorScheme.fromSeed(
      seedColor: purple,
      brightness: night ? Brightness.dark : Brightness.light,
    );
    final bg = night ? const Color(0xff0a0d14) : const Color(0xfff7f7fc);
    return ThemeData(
      fontFamily: 'Roboto',
      colorScheme: scheme.copyWith(
        primary: night ? const Color(0xffca9aff) : purple,
      ),
      scaffoldBackgroundColor: bg,
      appBarTheme: AppBarTheme(backgroundColor: bg),
      cardTheme: CardThemeData(
        elevation: 0,
        color: night ? const Color(0xff20222d) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(12)),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: purple,
          foregroundColor: Colors.white,
          minimumSize: const Size(48, 52),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: dark,
    builder: (_, night, child) => MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Mpepo',
      theme: theme(night),
      locale: const Locale('fr'),
      supportedLocales: const [Locale('fr')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Api.autonomous ? const PrivateHome() : const Start(),
    ),
  );
}
