param([switch]$Repair)
$mode = if ($Repair) { "repair" } else { "install" }
$ErrorActionPreference = 'Stop'
$server = Read-Host "Compte SSH habituel (utilisateur@serveur ou alias SSH)"
if ($server -notmatch '^[a-zA-Z0-9_][a-zA-Z0-9_.@-]*$') { throw "Adresse SSH invalide" }
$folder = "mpepo-" + [guid]::NewGuid().ToString('N')
$file = Join-Path $env:TEMP "$folder.tar"
Push-Location (Join-Path $PSScriptRoot '../..')
try {
    git archive --format=tar "--output=$file" HEAD backend infrastructure/vps/install.sh
    if ($LASTEXITCODE) { throw "Archive impossible" }
    scp $file "${server}:$folder.tar"
    if ($LASTEXITCODE) { throw "Transfert impossible" }
    ssh -t $server "umask 077 && mkdir $folder && tar -xf $folder.tar -C $folder && rm $folder.tar && bash $folder/infrastructure/vps/install.sh $mode"
    if ($LASTEXITCODE) { throw "Deploiement interrompu. Verifier la sortie avant toute reprise." }
    Write-Host "Tunnel a lancer dans un terminal dedie :"
    Write-Host "ssh -N -o ExitOnForwardFailure=yes -L 127.0.0.1:18765:/opt/mpepo-search-pp/run/api.sock $server"
} finally {
    Pop-Location
    if (Test-Path $file) { Remove-Item -LiteralPath $file }
}
