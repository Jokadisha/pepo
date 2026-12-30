#!/usr/bin/env bash
set -euo pipefail
umask 077
cd "$(dirname "$0")/../.."
base=/opt/mpepo-mobile-pp
cfg=$base/config
ip=191.45.14.118
name=mpepo-office-pp
[[ $(id -un) == nzila-admin && -t 0 && -O $base && -f $cfg/smtp.json ]]
exec 8>"$base/office-release.lock"
flock -n 8
sudo -v
d(){ sudo docker "$@"; }
[[ $(d inspect -f '{{.State.Running}}' mpepo-mobile-pp) == true ]]
if d inspect --type container "$name" >/dev/null 2>&1; then
  echo "Bureau déjà installé. Aucun remplacement."; exit 1
fi
[[ -z $(ss -H -ltn 'sport = :3141') ]]
[[ $(awk '/MemAvailable/{print $2}' /proc/meminfo) -gt 1900000 && $(df -Pk /opt|awk 'END{print $4}') -gt 6000000 ]] || { echo 'Capacité insuffisante'; exit 1; }
openssl verify -CAfile "$base/ca.pem" -verify_ip "$ip" "$cfg/server.crt"
python3 infrastructure/backup/mpepo.py audit
stage=$(mktemp -d)
trap 'rm -rf -- "$stage"' EXIT
git archive HEAD:apps/backoffice | tar -x -C "$stage"
chmod -R go+rX "$stage"/*
d build -t "$name:release" -f infrastructure/backoffice/Dockerfile "$stage"
python3 - <<'PY'
from infrastructure.backup import mpepo as b
from cryptography.fernet import Fernet
import secrets
backup=b.snapshot(b.BASE/'data/holds.db', b.ROOT)
b.verify_copy(backup,b.ROOT)
print('Restauration vérifiée',backup)
cfg=b.BASE/'config'
key,gate=cfg/'office.key',cfg/'office.gate'
if not key.exists() and not gate.exists():
    b.publish(key,Fernet.generate_key())
    b.publish(gate,secrets.token_hex(32).encode())
for path in (key,gate): b.private(path)
Fernet(key.read_bytes().strip())
if len(gate.read_text().strip())<40: raise ValueError('office.gate')
PY
bash infrastructure/vps/mobile.sh "$ip" update
d run -d --name "$name" --network host --user "$(id -u):$(id -g)" \
  --memory 384m --cpus 0.6 --pids-limit 96 --read-only --tmpfs /tmp:size=32m \
  --cap-drop ALL --security-opt no-new-privileges:true --restart unless-stopped \
  --log-opt max-size=5m --log-opt max-file=2 \
  -v "$cfg/office.gate:/gate:ro" -v "$base/ca.pem:/ca.pem:ro" \
  -e NODE_EXTRA_CA_CERTS=/ca.pem -e OFFICE_API="https://$ip:18443" \
  -e OFFICE_ORIGIN="https://$ip:19443" "$name:release"
for i in {1..25}; do
  if curl -fsS --max-time 3 http://127.0.0.1:3141/ >/dev/null 2>&1 &&
     [[ $(curl -sS --max-time 5 -o /dev/null -w '%{http_code}' http://127.0.0.1:3141/api/loyalty) == 401 ]]; then
    echo 'Bureau local OK. API fidélité protégée. Aucun port public du bureau ouvert.'
    exit 0
  fi
  sleep 1
done
d stop "$name"
echo 'Contrôle du bureau en échec. Vérifier le service mobile et les logs du bureau.'
exit 1
