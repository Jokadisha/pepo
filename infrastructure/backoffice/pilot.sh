#!/usr/bin/env bash
# Local preproduction pilot, isolated from the VPS and from mobile data.
set -euo pipefail
umask 077
cd "$(dirname "$0")/../.."
root=$PWD
dir="$HOME/.mpepo-office-local"
mkdir -p "$dir"
[[ -O $dir && ! -L $dir && $(stat -c %a "$dir") == 700 ]]
export MPEPO_STORE=local MPEPO_DB="$dir/pilot.db"
export OFFICE_API=http://127.0.0.1:8151 OFFICE_ORIGIN=http://127.0.0.1:3141
export NEXT_TELEMETRY_DISABLED=1
if [[ ! -f "$dir/office.key" && ! -e "$MPEPO_DB" ]]; then
  python3 -c 'from cryptography.fernet import Fernet;print(Fernet.generate_key().decode())' > "$dir/office.key"
  python3 -c 'import secrets;print(secrets.token_hex(32))' > "$dir/office.gate"
fi
OFFICE_GATE=$(<"$dir/office.gate")
export OFFICE_GATE
cd backend
OFFICE_KEY=$(<"$dir/office.key")
export OFFICE_KEY
if [[ ${1:-} == init ]]; then
  read -rp "Adresse de la direction : " email
  exec python3 -m app.features.administration.auth "$email"
fi
[[ -s "$MPEPO_DB" ]] || { echo "Initialiser le compte Direction avant le démarrage"; exit 1; }
python3 -c 'import secrets,uvicorn; from app.mobile_pp import create; uvicorn.run(create(secrets.token_hex(32)),host="127.0.0.1",port=8151,access_log=False)' &
pid=$!
trap 'kill "$pid" 2>/dev/null || true' EXIT
unset OFFICE_KEY
cd "$root/apps/backoffice"
sleep 2
kill -0 "$pid"
npm run dev -- --hostname 127.0.0.1 --port 3141
