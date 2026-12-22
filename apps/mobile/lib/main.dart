import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'features/search/home.dart';

void main() => runApp(const Mpepo());

class Mpepo extends StatelessWidget {
  const Mpepo({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Mpepo',
    debugShowCheckedModeBanner: false,
    locale: const Locale('fr'),
    supportedLocales: const [Locale('fr')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: ThemeData(
      scaffoldBackgroundColor: const Color(0xfff8f5f2),
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff702044)),
      filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(
        minimumSize: const Size(0, 54),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      )),
    ),
    home: const Home(),
  );
}
