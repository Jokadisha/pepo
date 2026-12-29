#!/usr/bin/env bash
# Run from the checked-out repository in Hostinger's interactive web terminal.
set -euo pipefail
umask 077
cd "$(dirname "$0")/../.."
base=/opt/mpepo-mobile-pp
if [[ $EUID == 0 ]]; then
  echo "Ouvrir une session avec su - nzila-admin avant cette commande."
  exit 1
fi
[[ -t 0 && -O $base && -r $base/ca.pem && -r $base/config/server.crt ]] || { echo "Installation Mpepo ou terminal absent."; exit 1; }
ip=$(openssl x509 -in "$base/config/server.crt" -noout -ext subjectAltName |
  sed -nE 's/.*IP Address:([0-9.]+).*/\1/p')
python3 -c 'import ipaddress,sys; ipaddress.IPv4Address(sys.argv[1])' "$ip"
openssl verify -CAfile "$base/ca.pem" -verify_ip "$ip" "$base/config/server.crt"
if [[ ${1:-} != --show ]]; then
  bash infrastructure/vps/mobile.sh "$ip" update
fi
echo 'Configuration HTTPS publique à copier dans Mpepo Test :'
printf 'https://%s:18443\n' "$ip"
cat "$base/ca.pem"
