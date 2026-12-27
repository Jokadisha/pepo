// Run from apps/mobile. Only copy missing native projects.
import 'dart:io';

void copyTree(Directory source, Directory target) {
  target.createSync(recursive: true);
  for (final entity in source.listSync(followLinks: false)) {
    final path =
        target.path +
        Platform.pathSeparator +
        entity.path.split(Platform.pathSeparator).last;
    if (entity is Directory) copyTree(entity, Directory(path));
    if (entity is File) entity.copySync(path);
  }
}

void main() {
  if (!File('lib/main.dart').existsSync()) {
    throw StateError('Exécuter dans apps/mobile');
  }
  final tmp = Directory.systemTemp.createTempSync('mpepo_');
  try {
    final result = Process.runSync('flutter', [
      'create',
      '--no-pub',
      '--platforms=android,ios',
      '--org',
      'tech.mpepo',
      '--project-name',
      'mpepo',
      tmp.path,
    ], runInShell: true);
    if (result.exitCode != 0) throw StateError(result.stderr.toString());
    for (final platform in ['android', 'ios']) {
      if (!Directory(platform).existsSync()) {
        copyTree(Directory('${tmp.path}/$platform'), Directory(platform));
      }
    }
    final plist = File('ios/Runner/Info.plist');
    if (plist.existsSync()) {
      var xml = plist.readAsStringSync();
      for (final entry in {
        'NSFaceIDUsageDescription': 'Déverrouillez votre session Mpepo.',
        'NSCameraUsageDescription':
            'Photographier un document de test à votre demande.',
        'NSPhotoLibraryUsageDescription':
            'Prévisualiser une photo choisie sur cet appareil.',
      }.entries) {
        if (!xml.contains('<key>${entry.key}</key>')) {
          final pos = xml.lastIndexOf('</dict>');
          if (pos >= 0)
            xml = xml.replaceRange(
              pos,
              pos,
              '<key>${entry.key}</key><string>${entry.value}</string>\n',
            );
        }
      }
      plist.writeAsStringSync(xml);
    }
    final mainManifest = File('android/app/src/main/AndroidManifest.xml');
    if (mainManifest.existsSync()) {
      final xml = mainManifest.readAsStringSync();
      if (!xml.contains('android.permission.INTERNET')) {
        mainManifest.writeAsStringSync(
          xml.replaceFirst(
            '<application',
            '<uses-permission android:name="android.permission.INTERNET" />\n    <application',
          ),
        );
      }
    }
    if (mainManifest.existsSync()) {
      final xml = mainManifest.readAsStringSync();
      if (!xml.contains('android.permission.USE_BIOMETRIC')) {
        mainManifest.writeAsStringSync(xml.replaceFirst('<application',
          '<uses-permission android:name="android.permission.USE_BIOMETRIC" />\n    <application'));
      }
    }
    for (final entry in Directory('android/app/src/main').listSync(recursive: true).whereType<File>()) {
      if (entry.path.endsWith('MainActivity.kt') || entry.path.endsWith('MainActivity.java')) {
        final source = entry.readAsStringSync();
        if (source.contains('FlutterActivity')) {
          entry.writeAsStringSync(source.replaceAll('FlutterActivity','FlutterFragmentActivity'));
        }
      }
      if (entry.path.endsWith('styles.xml')) {
        final xml = entry.readAsStringSync();
        entry.writeAsStringSync(xml.replaceAll(
          RegExp(r'name="LaunchTheme" parent="[^"]+"'),
          'name="LaunchTheme" parent="Theme.AppCompat.DayNight.NoActionBar"'));
      }
    }
    final icon = File('android/app/src/main/res/drawable/mpepo_mark.xml');
    if (!icon.existsSync()) {
      icon.createSync(recursive: true);
      icon.writeAsStringSync(
        '''<vector xmlns:android="http://schemas.android.com/apk/res/android" android:width="108dp" android:height="108dp" android:viewportWidth="108" android:viewportHeight="108">
        <path android:fillColor="#8000F5" android:pathData="M0,0H108V108H0Z"/>
        <path android:fillColor="#FFFFFF" android:pathData="M22,34L88,22L65,86L51,59L74,34L43,54Z"/>
      </vector>''',
      );
    }
    if (mainManifest.existsSync()) {
      mainManifest.writeAsStringSync(
        mainManifest
            .readAsStringSync()
            .replaceFirst('@mipmap/ic_launcher', '@drawable/mpepo_mark')
            .replaceFirst('android:label="mpepo"', 'android:label="Mpepo"'),
      );
    }
    final manifest = File('android/app/src/debug/AndroidManifest.xml');
    if (manifest.existsSync()) {
      final xml = manifest.readAsStringSync();
      if (!xml.contains('<application')) {
        manifest.writeAsStringSync(
          xml.replaceFirst(
            '</manifest>',
            '<application android:usesCleartextTraffic="true" />\n</manifest>',
          ),
        );
      }
    }
  } finally {
    tmp.deleteSync(recursive: true);
  }
}
