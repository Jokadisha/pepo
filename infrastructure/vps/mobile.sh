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
if [[ -e $base || -e /etc/systemd/system/$name.socket || -e /etc/systemd/system/$name.service ]] ||
   d container inspect "$name" >/dev/null 2>&1 || d network inspect "$name" >/dev/null 2>&1 ||
   [[ -n $(ss -H -ltn 'sport = :18443') ]]; then
  echo 'Installation existante ou port utilise. Aucun remplacement.'; exit 1
fi
[[ $(awk '/MemAvailable/{print $2}' /proc/meminfo) -ge 786432 && $(df -Pk /opt | awk 'END{print $4}') -ge 3145728 ]]
echo "Activer HTTPS sur TCP 18443 pour $ip, ajouter un service Mpepo et autoriser les PNR fictifs."
read -rp 'Taper MPEPO pour continuer : ' ok
[[ $ok == MPEPO ]] || exit 1
d build -t "$name:private" backend
sudo mkdir -m700 "$base"
sudo chown "$(id -u):$(id -g)" "$base"
cd "$base"
mkdir socket data
bash "$src/infrastructure/vps/certs.sh" "$ip"
d network create "$name" >/dev/null
d run -d --name "$name" --network "$name" --user "$(id -u):$(id -g)" \
  --cpus 0.5 --memory 320m --pids-limit 80 --read-only --tmpfs /tmp:rw,nosuid,nodev,noexec,size=24m \
  --cap-drop ALL --security-opt no-new-privileges:true --restart unless-stopped \
  --log-opt max-size=5m --log-opt max-file=2 \
  -v "$base/socket:/socket" -v "$base/data:/data" -v "$base/config:/run/config:ro" \
  -v "$cred:/run/travelport.json:ro" "$name:private" python -m app.mobile_pp
for i in {1..30}; do
  [[ -S socket/api.sock ]] && break
  sleep 1
done
probe() {
  printf 'Authorization: Bearer %s\n' "$(cat config/operator)" | curl --noproxy '*' -fsS --max-time 10 --cacert ca.pem -H @- "$@" "https://$ip:18443/health"
}
probe --unix-socket "$base/socket/api.sock"
echo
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
