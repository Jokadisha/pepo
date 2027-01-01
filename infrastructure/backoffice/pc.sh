#!/bin/bash
set -euo pipefail
umask 077
cd "$(dirname "$0")"
dir="$HOME/.mpepo-mtls"
[[ $(id -un) == nzila-admin && -t 0 && -O $dir && $(stat -c %a "$dir") == 700 ]]
[[ -r $dir/ca.key && -r $dir/ca.pem ]]
file="$dir/Mpepo-PC.p12"
if [[ ! -e $file ]]; then
  tmp=$(mktemp -d /dev/shm/mpepo-pc.XXXXXXXX)
  trap 'rm -rf -- "$tmp"' EXIT
  openssl req -newkey rsa:3072 -nodes -subj '/CN=Mpepo-PC' -keyout "$tmp/key" -out "$tmp/req" 2>"$tmp/log" || { cat "$tmp/log"; exit 1; }
  printf 'basicConstraints=critical,CA:FALSE\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=clientAuth\n' > "$tmp/ext"
  openssl x509 -req -in "$tmp/req" -CA "$dir/ca.pem" -CAkey "$dir/ca.key" -set_serial "0x$(openssl rand -hex 16)" -days 180 -extfile "$tmp/ext" -out "$tmp/crt"
  openssl verify -purpose sslclient -CAfile "$dir/ca.pem" "$tmp/crt"
  IFS= read -rs -p 'Mot de passe du certificat PC (16 caractères minimum) : ' pass; echo
  IFS= read -rs -p 'Confirmer : ' again; echo
  [[ $pass == "$again" && ${#pass} -ge 16 ]] || { echo 'Mots de passe différents ou trop courts'; exit 1; }
  openssl pkcs12 -export -name Mpepo-PC -inkey "$tmp/key" -in "$tmp/crt" -passout stdin -out "$tmp/pc.p12" <<<"$pass"
  openssl pkcs12 -in "$tmp/pc.p12" -noout -passin stdin <<<"$pass"
  unset pass again
  install -m600 "$tmp/pc.p12" "$file"
  rm -rf -- "$tmp"
  trap - EXIT
else
  echo 'Réutilisation du certificat PC existant.'
fi
sha256sum "$file"
bash transfer.sh pc
