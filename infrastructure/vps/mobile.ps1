param([switch]$Update, [switch]$BuildOnly, [switch]$DebugApk, [string]$Jdk21)
$previousOpts = $env:GRADLE_OPTS
$ErrorActionPreference = 'Stop'
$ip = (ssh -G mpepo-vps | Select-String '^hostname ' | Select-Object -First 1).Line.Split(' ')[1]
if ($ip -notmatch '^\d+\.\d+\.\d+\.\d+$') {throw 'Adresse IPv4 requise dans le profil SSH'}
$folder = 'mpepo-mobile-' + [guid]::NewGuid().ToString('N')
$file = Join-Path $env:TEMP "$folder.tar"
Push-Location (Join-Path $PSScriptRoot '../..')
try {
    if ($Update -and $BuildOnly) {throw 'Choisir Update ou BuildOnly'}
    $operation = if ($Update) {'update'} else {'install'}
    if (!$BuildOnly) {
        git archive --format=tar "--output=$file" HEAD backend infrastructure/vps/mobile.sh infrastructure/vps/certs.sh
        if ($LASTEXITCODE) {throw 'Archive impossible'}
        scp $file "mpepo-vps:$folder.tar"
        if ($LASTEXITCODE) {throw 'Transfert impossible'}
        ssh -t mpepo-vps "umask 077 && mkdir $folder && tar -xf $folder.tar -C $folder && rm $folder.tar && bash $folder/infrastructure/vps/mobile.sh $ip $operation"
        if ($LASTEXITCODE) {throw 'Installation interrompue. Ne pas relancer sans diagnostic.'}
    }
    $ca = ssh mpepo-vps "base64 -w0 /opt/mpepo-mobile-pp/ca.pem"
    if ($LASTEXITCODE -or !$ca) {throw 'Certificat public indisponible'}
    Set-Location apps/mobile
    dart bootstrap.dart
    if ($LASTEXITCODE) {throw 'Erreur bootstrap'}
    flutter pub get
    if ($LASTEXITCODE) {throw 'Erreur dependances'}
    $mode = 'release'
    if ($DebugApk) {
        $mode = 'debug'
    } else {
        $candidates = @($Jdk21)
        if (!$Jdk21) {
            $candidates = @($env:JAVA_HOME_21_X64, $env:JAVA_HOME, "$env:ProgramFiles\Android\Android Studio\jbr")
            foreach ($pattern in @('Microsoft\jdk-21*','Eclipse Adoptium\jdk-21*','Java\jdk-21*','Zulu\zulu-21*')) {
                $candidates += @(Get-ChildItem -Directory -Path "$env:ProgramFiles\$pattern" -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName })
            }
        }
        $selected = $null
        foreach ($candidate in $candidates) {
            if (!$candidate -or !(Test-Path -LiteralPath "$candidate\bin\javac.exe") -or !(Test-Path -LiteralPath "$candidate\release")) {continue}
            if (Select-String -LiteralPath "$candidate\release" -Pattern '^JAVA_VERSION="21[."]' -Quiet) {
                $selected = (Resolve-Path -LiteralPath $candidate).Path
                break
            }
        }
        if (!$selected) {throw 'JDK 21 absent. Installer Microsoft.OpenJDK.21 ou utiliser -BuildOnly -DebugApk pour le test.'}
        Write-Host "JDK Gradle Mpepo : $selected"
        $env:GRADLE_OPTS = "$previousOpts " + '"-Dorg.gradle.java.home=' + $selected + '"'
    }
    flutter build apk "--$mode" --target-platform android-arm64 --dart-define=MPEPO_PRIVATE=true "--dart-define=API_URL=https://${ip}:18443" "--dart-define=MPEPO_CA=$ca"
    if ($LASTEXITCODE) {throw 'Erreur Flutter'}
    Write-Host "APK : $PWD\build\app\outputs\flutter-apk\app-$mode.apk"
} finally {
    $env:GRADLE_OPTS = $previousOpts
    Pop-Location
    if (Test-Path $file) {Remove-Item -LiteralPath $file}
}
