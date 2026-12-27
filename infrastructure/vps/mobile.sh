#!/usr/bin/env bash
set -euo pipefail
umask 077
cd "$(dirname "$0")/../.."
src=$PWD
ip=$1
base=/opt/mpepo-mobile-pp
name=mpepo-mobile-pp
cred=/opt/mpepo-search-pp/travelport.json
proxy=/usr/lib/systemd/systemd-socket-proxyd
[[ -x $proxy ]] || proxy=/lib/systemd/systemd-socket-proxyd
[[ $EUID != 0 && -O $cred && -r $cred && -x $proxy && -t 0 ]] || { echo 'Compte, secrets ou proxy systemd indisponibles'; exit 1; }
python3 -c 'import ipaddress,sys;ipaddress.IPv4Address(sys.argv[1])' "$ip"
sudo -v
d() { sudo docker "$@"; }
image=$name:private
mode=${2:-install}
if [[ $mode == update ]]; then
  [[ -O $base && -r $base/config/operator && -r $base/ca.pem && -d $base/data ]]
  exec 9>"$base/update.lock"
  flock -n 9
  systemctl is-active --quiet "$name.socket"
  old=$(d inspect --type container --format '{{.Id}}' "$name")
  [[ $(d inspect -f '{{.State.Running}}' "$old") == true ]]
  [[ $(d inspect -f '{{.HostConfig.NetworkMode}}' "$old") == "$name" ]]
  image=$name:update-${old:0:12}
  backup=$name-old-${old:0:12}
  read -rp 'Mettre a jour Mpepo uniquement, sans reservation en cours. Taper MPEPO : ' ok
  [[ $ok == MPEPO ]]
  d build -t "$image" backend
  d run --rm --network none --user "$(id -u):$(id -g)" "$image" python -c 'from app.mobile_pp import create'
  cd "$base"
  rollback() {
    local status=$?
    trap - EXIT
    if [[ $(d inspect -f '{{.Config.Image}}' "$name" 2>/dev/null || true) == "$image" ]]; then
      d rm -f "$name" >/dev/null
    fi
    if [[ $(d inspect -f '{{.Name}}' "$old") == "/$backup" ]]; then
      d rename "$old" "$name"
    fi
    d start "$old"
    echo 'Retour au conteneur precedent. Verifier son etat.'
    exit "$status"
  }
  python3 "$src/backend/app/features/accounts/mailer.py" "$base/config"
  trap rollback EXIT
  d stop -t 120 "$old"
  d rename "$old" "$backup"
  if [[ -S socket/api.sock ]]; then rm socket/api.sock; fi
else
  [[ $mode == install ]]
  if [[ -e $base || -e /etc/systemd/system/$name.socket || -e /etc/systemd/system/$name.service ]] ||
     d container inspect "$name" >/dev/null 2>&1 || d network inspect "$name" >/dev/null 2>&1 ||
     [[ -n $(ss -H -ltn 'sport = :18443') ]]; then
    echo 'Installation existante ou port utilise. Aucun remplacement.'; exit 1
  fi
  [[ $(awk '/MemAvailable/{print $2}' /proc/meminfo) -ge 786432 && $(df -Pk /opt | awk 'END{print $4}') -ge 3145728 ]]
  echo "Activer HTTPS sur TCP 18443 pour $ip, ajouter un service Mpepo et autoriser les reservations en preproduction."
  read -rp 'Taper MPEPO pour continuer : ' ok
  [[ $ok == MPEPO ]] || exit 1
  d build -t "$name:private" backend
  python3 "$src/backend/app/features/accounts/mailer.py" "$src"
  sudo mkdir -m700 "$base"
  sudo chown "$(id -u):$(id -g)" "$base"
  cd "$base"
  mkdir socket data
  bash "$src/infrastructure/vps/certs.sh" "$ip"
  mv "$src/smtp.json" config/smtp.json
  d network create "$name" >/dev/null
fi
d run -d --name "$name" --network "$name" --user "$(id -u):$(id -g)" \
  --cpus 0.5 --memory 320m --pids-limit 80 --read-only --tmpfs /tmp:rw,nosuid,nodev,noexec,size=24m \
  --cap-drop ALL --security-opt no-new-privileges:true --restart unless-stopped \
  --log-opt max-size=5m --log-opt max-file=2 \
  -v "$base/socket:/socket" -v "$base/data:/data" -v "$base/config:/run/config:ro" \
  -v "$cred:/run/travelport.json:ro" "$image" python -m app.mobile_pp
for i in {1..30}; do
  [[ -S socket/api.sock ]] && break
  sleep 1
done
probe() {
  printf 'Authorization: Bearer %s\n' "$(cat config/operator)" | curl --noproxy '*' -fsS --max-time 10 --cacert ca.pem -H @- "$@" "https://$ip:18443/health"
}
probe --unix-socket "$base/socket/api.sock"
echo
if [[ $mode == update ]]; then
  printf 'Authorization: Bearer %s\n' "$(cat config/operator)" |
    curl --noproxy '*' --connect-to "$ip:18443:127.0.0.1:18443" -fsS --max-time 10 --cacert ca.pem -H @- "https://$ip:18443/v1/flights/travelport/capabilities" |
    python3 -c 'import json,sys; c=json.load(sys.stdin); assert c["manual_passengers"] and c["accounts"] and c["email_otp"]'
  trap - EXIT
  echo "Mpepo HTTPS mis a jour. Ancien conteneur arrete : $backup"
  exit 0
fi
sudo tee "/etc/systemd/system/$name.socket" >/dev/null <<EOF
[Socket]
ListenStream=0.0.0.0:18443
[Install]
WantedBy=sockets.target
EOF
sudo tee "/etc/systemd/system/$name.service" >/dev/null <<EOF
[Unit]
Requires=$name.socket
After=$name.socket
[Service]
User=$(id -u)
ExecStart=$proxy --connections-max=32 $base/socket/api.sock
NoNewPrivileges=true
ProtectSystem=strict
ProtectHome=true
PrivateTmp=true
EOF
sudo systemctl daemon-reload
sudo systemctl enable --now "$name.socket"
probe --connect-to "$ip:18443:127.0.0.1:18443"
echo
echo "HTTPS local OK. Verifier le pare-feu TCP 18443. Ne pas partager le code prive."
sudo ufw status
