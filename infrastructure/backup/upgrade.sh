#!/usr/bin/env bash
set -euo pipefail
umask 077
cd "$(dirname "$0")"
[[ $(id -un) == nzila-admin && $HOME == /home/nzila-admin ]]
dest="$HOME/.local/lib/mpepo/mpepo.py"
root="$HOME/.mpepo-backup"
[[ -f "$dest" && ! -L "$dest" && -s "$root/key" ]]
grep -Fxq '30 2 * * * nzila-admin umask 077 && /usr/bin/python3 /home/nzila-admin/.local/lib/mpepo/mpepo.py backup >> /home/nzila-admin/.local/state/mpepo/backup.log 2>&1' /etc/cron.d/mpepo-backup
/usr/bin/python3 -m unittest discover -s . -v
/usr/bin/python3 mpepo.py audit
read -rp "Adresse personnelle pour les alertes et un mail de test (Entrée pour ignorer) : " email
if [[ -n $email ]]; then
  [[ $email =~ ^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$ ]]
  temp=$(mktemp "$root/.address.XXXXXXXX")
  printf '%s\n' "$email" > "$temp"
  mv -T "$temp" "$root/alert-email"
fi
tmp=$(mktemp "$dest.XXXXXXXX")
trap 'rm -f -- "$tmp"' EXIT
install -m700 mpepo.py "$tmp"
env -i HOME="$HOME" PATH=/usr/local/bin:/usr/bin:/bin /usr/bin/python3 "$tmp" backup
if ! cmp -s "$dest" "$tmp"; then
  cp -p "$dest" "$dest.previous"
  mv -T "$tmp" "$dest"
fi
echo "OK installation Mpepo"
if [[ -n $email ]]; then
  /usr/bin/python3 "$dest" test-alert
fi
