import 'package:local_auth/local_auth.dart';
import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:url_launcher/url_launcher.dart';
import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:image_picker/image_picker.dart';
import 'core/api.dart';

part 'features/onboarding/start.dart';
part 'features/search/home.dart';
part 'features/search/design.dart';
part 'features/bookings/results.dart';
part 'features/bookings/pp.dart';
part 'features/bookings/checkout.dart';
part 'features/tickets/tickets.dart';
part 'features/account/profile.dart';
part 'features/help/help.dart';

void main() => runApp(const Mpepo());
final dark = ValueNotifier(false);
const mpepoOrange = Color(0xffeb441d);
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
      seedColor: mpepoOrange,
      brightness: night ? Brightness.dark : Brightness.light,
    );
    final bg = night ? const Color(0xff0a0d14) : Colors.white;
    return ThemeData(
      fontFamily: 'Roboto',
      colorScheme: scheme.copyWith(
        primary: night ? const Color(0xffffad97) : mpepoOrange,
      ),
      scaffoldBackgroundColor: bg,
      appBarTheme: AppBarTheme(
        backgroundColor: bg,
        centerTitle: true,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: TextStyle(
          fontFamily: "Roboto",
          color: night ? Colors.white : Colors.black,
          fontSize: 20,
          fontWeight: FontWeight.w500,
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: Color(0xffeaeaea),
        thickness: 1,
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          side: const BorderSide(color: mpepoOrange),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 7,
        shadowColor: Colors.black26,
        surfaceTintColor: Colors.transparent,
        color: night ? const Color(0xff20222d) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
      ),
      inputDecorationTheme: const InputDecorationTheme(
        floatingLabelBehavior: FloatingLabelBehavior.always,
        enabledBorder: OutlineInputBorder(
          borderSide: BorderSide(color: Color(0xffdedede)),
          borderRadius: BorderRadius.all(Radius.circular(7)),
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(12)),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: mpepoOrange,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
          disabledBackgroundColor: const Color(0xffffb39f),
          disabledForegroundColor: Colors.white,
          minimumSize: const Size(48, 48),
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
      home: const Start(),
    ),
  );
}
