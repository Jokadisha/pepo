#!/usr/bin/env bash
# Disposable Linux checkout only. Never sign with the Flutter debug fallback.
set -euo pipefail
umask 077
cd "$(dirname "$0")/../../apps/mobile"
: "${MPEPO_STORE:?}" "${MPEPO_ALIAS:?}" "${MPEPO_STORE_PASSWORD:?}" "${MPEPO_KEY_PASSWORD:?}" "${MPEPO_CERT_SHA256:?}"
[[ $MPEPO_STORE = /* && -f $MPEPO_STORE && $MPEPO_CERT_SHA256 =~ ^[a-f0-9]{64}$ ]]
command -v apksigner >/dev/null
[[ ! -e android ]] || { echo "Copie propre sans android/ requise"; exit 1; }
dart bootstrap.dart
flutter pub get
python3 - <<'PY'
from pathlib import Path
p = Path("android/app/build.gradle.kts")
s = p.read_text()
for old, new in [
    ('applicationId = "tech.mpepo.mpepo"', 'applicationId = "tech.mpepo.mpepo.pp"'),
    ('buildTypes {', '''signingConfigs {
        create("mpepoPP") {
            storeFile = file(System.getenv("MPEPO_STORE"))
            storePassword = System.getenv("MPEPO_STORE_PASSWORD")
            keyAlias = System.getenv("MPEPO_ALIAS")
            keyPassword = System.getenv("MPEPO_KEY_PASSWORD")
        }
    }
    buildTypes {'''),
    ('signingConfig = signingConfigs.getByName("debug")',
     'signingConfig = signingConfigs.getByName("mpepoPP")')]:
    if s.count(old) != 1:
        raise SystemExit("Vérifier le modèle Gradle Flutter avant signature")
    s = s.replace(old, new)
p.write_text(s)
p = Path("android/app/src/main/AndroidManifest.xml")
s = p.read_text()
if s.count("<application") != 1:
    raise SystemExit("Manifest inattendu")
p.write_text(s.replace("<application", '<application android:allowBackup="false" android:usesCleartextTraffic="false"'))
PY
flutter build apk --release --obfuscate --split-debug-info=build/symbols --target-platform android-arm64 --dart-define=MPEPO_PRIVATE=true --dart-define=MPEPO_PORTABLE=true
apk=build/app/outputs/flutter-apk/app-release.apk
apksigner verify --print-certs "$apk" | grep -Fx "Signer #1 certificate SHA-256 digest: $MPEPO_CERT_SHA256"
sha256sum "$apk"
