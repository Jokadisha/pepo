#!/usr/bin/env bash
set -euo pipefail
umask 077
cd "$(dirname "$0")"
[[ $(id -un) == nzila-admin && -t 0 ]]
base=/opt/mpepo-mobile-pp
exec 8>"$base/office-release.lock"
flock -n 8
office=mpepo-office-pp
proxy=mpepo-office-tls
host=admin.mpepo.tech
url=https://$host:19443
live=/opt/mpepo-ssl/letsencrypt/live/$host
dir=$HOME/.mpepo-mtls
sudo -v
d(){ sudo docker "$@"; }
[[ -z $(ss -H -ltn 'sport = :19443') ]]
sudo ufw status | grep -q 'Status: active'
if sudo ufw status | grep 19443 >/dev/null; then echo 'Vérifier la règle 19443 avant installation'; exit 1; fi
old=$(d inspect -f '{{.Id}}' "$office")
image=$(d inspect -f '{{.Image}}' "$office")
[[ $(d inspect -f '{{.State.Running}}' "$old") == true ]]
backup=$office-before-tls
for name in "$proxy" "$backup"; do
  if d container inspect "$name" >/dev/null 2>&1; then echo "Déjà présent : $name"; exit 1; fi
done
sudo openssl x509 -in "$live/fullchain.pem" -checkend 86400 -noout
d pull nginx:stable-alpine
nginx=$(d image inspect -f '{{.Id}}' nginx:stable-alpine)
tmp=$(mktemp -d /dev/shm/mpepo.XXXXXXXX)
trap 'rm -rf -- "$tmp"' EXIT
if [[ ! -e $dir ]]; then
  mkdir -m700 "$dir"
  openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 730 -subj '/CN=Mpepo Office Devices' -addext 'basicConstraints=critical,CA:TRUE,pathlen:0' -addext 'keyUsage=critical,keyCertSign,cRLSign' -keyout "$dir/ca.key" -out "$dir/ca.pem"
fi
[[ -O $dir && ! -L $dir && $(stat -c %a "$dir") == 700 && -f $dir/ca.key ]]
issue(){
  openssl req -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -subj "/CN=$1" -keyout "$tmp/$1.key" -out "$tmp/$1.csr"
  printf 'basicConstraints=critical,CA:FALSE\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=clientAuth\n' > "$tmp/ext"
  openssl x509 -req -in "$tmp/$1.csr" -CA "$dir/ca.pem" -CAkey "$dir/ca.key" -set_serial "0x$(openssl rand -hex 16)" -days "$2" -extfile "$tmp/ext" -out "$tmp/$1.crt"
  openssl verify -purpose sslclient -CAfile "$dir/ca.pem" "$tmp/$1.crt"
}
if [[ ! -e $dir/TECNO.p12 ]]; then
  issue TECNO 180
  echo 'Choisir une phrase secrète unique pour le TECNO (16 caractères minimum).'
  read -rs -p 'Phrase : ' pass; echo
  read -rs -p 'Confirmer : ' again; echo
  [[ $pass == "$again" && ${#pass} -ge 16 ]]
  openssl pkcs12 -export -name Mpepo -inkey "$tmp/TECNO.key" -in "$tmp/TECNO.crt" -certfile "$dir/ca.pem" -passout stdin -out "$dir/TECNO.tmp" <<<"$pass"
  unset pass again
  mv "$dir/TECNO.tmp" "$dir/TECNO.p12"
fi
issue check 1
sudo install -m600 office.conf /opt/mpepo-ssl/office.conf
args=(--network host --read-only --tmpfs /tmp:size=16m --memory 64m --pids-limit 32 --security-opt no-new-privileges:true
  -v /opt/mpepo-ssl/office.conf:/etc/nginx/nginx.conf:ro
  -v "$live/fullchain.pem:/tls/fullchain.pem:ro" -v "$live/privkey.pem:/tls/privkey.pem:ro"
  -v "$dir/ca.pem:/tls/client-ca.pem:ro" --entrypoint nginx)
d run --rm "${args[@]}" "$nginx" -t
rollback(){
  trap - ERR INT TERM
  set +e
  if [[ -n ${edge:-} ]]; then d rm -f "$edge"; fi
  if [[ -n ${new:-} ]]; then d rm -f "$new"; fi
  if [[ $(d inspect -f '{{.Name}}' "$old") == "/$backup" ]]; then d rename "$old" "$office"; fi
  d start "$old"
  echo 'Contrôler la reprise du bureau précédent.'
  exit 1
}
trap rollback ERR INT TERM
d stop "$old"
d rename "$old" "$backup"
new=$(d run -d --name "$office" --network host --user "$(id -u):$(id -g)" --memory 384m --cpus 0.6 --pids-limit 96 --read-only --tmpfs /tmp:size=32m --cap-drop ALL --security-opt no-new-privileges:true --restart unless-stopped --log-opt max-size=5m --log-opt max-file=2 -v "$base/config/office.gate:/gate:ro" -v "$base/ca.pem:/ca.pem:ro" -e NODE_EXTRA_CA_CERTS=/ca.pem -e OFFICE_API=https://191.45.14.118:18443 -e OFFICE_ORIGIN="$url" "$image")
edge=$(d run -d --name "$proxy" --restart unless-stopped --log-opt max-size=5m --log-opt max-file=2 "${args[@]}" "$nginx" -g 'daemon off;')
probe(){ curl --noproxy '*' --max-time 8 --resolve "$host:19443:127.0.0.1" -sS -o /dev/null -w '%{http_code}' "$@"; }
client=(--cert "$tmp/check.crt" --key "$tmp/check.key")
for i in {1..25}; do
  if [[ $(probe "${client[@]}" "$url/" 2>/dev/null) == 200 ]]; then break; fi
  sleep 1
done
[[ $(probe "$url/") == 400 ]]
echo 'Sans certificat : 400'
[[ $(probe "${client[@]}" "$url/") == 200 ]]
echo 'Avec certificat : 200'
[[ $(probe "${client[@]}" "$url/api/loyalty") == 401 ]]
echo 'Fidélité sans session : 401'
trap - ERR INT TERM
echo "Tests locaux OK. Pare-feu inchangé. Certificat chiffré : $dir/TECNO.p12"
