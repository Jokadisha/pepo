param([switch]$BuildOnly)
$ErrorActionPreference = 'Stop'
$ip = (ssh -G mpepo-vps | Select-String '^hostname ' | Select-Object -First 1).Line.Split(' ')[1]
if ($ip -notmatch '^\d+\.\d+\.\d+\.\d+$') {throw 'Adresse IPv4 requise dans le profil SSH'}
$folder = 'mpepo-mobile-' + [guid]::NewGuid().ToString('N')
$file = Join-Path $env:TEMP "$folder.tar"
Push-Location (Join-Path $PSScriptRoot '../..')
try {
    if (!$BuildOnly) {
        git archive --format=tar "--output=$file" HEAD backend infrastructure/vps/mobile.sh infrastructure/vps/certs.sh
        if ($LASTEXITCODE) {throw 'Archive impossible'}
        scp $file "mpepo-vps:$folder.tar"
        if ($LASTEXITCODE) {throw 'Transfert impossible'}
        ssh -t mpepo-vps "umask 077 && mkdir $folder && tar -xf $folder.tar -C $folder && rm $folder.tar && bash $folder/infrastructure/vps/mobile.sh $ip"
        if ($LASTEXITCODE) {throw 'Installation interrompue. Ne pas relancer sans diagnostic.'}
    }
    $ca = ssh mpepo-vps "base64 -w0 /opt/mpepo-mobile-pp/ca.pem"
    if ($LASTEXITCODE -or !$ca) {throw 'Certificat public indisponible'}
    Set-Location apps/mobile
    dart bootstrap.dart
    if ($LASTEXITCODE) {throw 'Erreur bootstrap'}
    flutter pub get
    if ($LASTEXITCODE) {throw 'Erreur dependances'}
    flutter build apk --release --target-platform android-arm64 --dart-define=MPEPO_PRIVATE=true "--dart-define=API_URL=https://${ip}:18443" "--dart-define=MPEPO_CA=$ca"
    if ($LASTEXITCODE) {throw 'Erreur Flutter'}
    Write-Host "APK : $PWD\build\app\outputs\flutter-apk\app-release.apk"
} finally {
    Pop-Location
    if (Test-Path $file) {Remove-Item -LiteralPath $file}
}
