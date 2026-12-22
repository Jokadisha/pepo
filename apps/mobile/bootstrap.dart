// Run from apps/mobile. Only copy missing native projects.
import 'dart:io';

void copyTree(Directory source, Directory target) {
  target.createSync(recursive: true);
  for (final entity in source.listSync(followLinks: false)) {
    final path = target.path + Platform.pathSeparator +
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
      'create', '--no-pub', '--platforms=android,ios',
      '--org', 'tech.mpepo', '--project-name', 'mpepo', tmp.path
    ], runInShell: true);
    if (result.exitCode != 0) throw StateError(result.stderr.toString());
    for (final platform in ['android', 'ios']) {
      if (!Directory(platform).existsSync()) {
        copyTree(Directory('${tmp.path}/$platform'), Directory(platform));
      }
    }
    final manifest = File('android/app/src/debug/AndroidManifest.xml');
    if (manifest.existsSync()) {
      final xml = manifest.readAsStringSync();
      if (!xml.contains('<application')) {
        manifest.writeAsStringSync(xml.replaceFirst('</manifest>',
            '<application android:usesCleartextTraffic="true" />\n</manifest>'));
      }
    }
  } finally {
    tmp.deleteSync(recursive: true);
  }
}
