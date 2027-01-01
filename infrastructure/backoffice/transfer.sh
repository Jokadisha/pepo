#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
case ${1:-tecno} in
  pc) file=Mpepo-PC.p12 ;;
  tecno) file=TECNO.p12 ;;
  *) exit 2 ;;
esac
[[ $(id -un) == nzila-admin && -t 0 && -r $HOME/.mpepo-mtls/$file ]]
exec 8>"$HOME/.mpepo-mtls/transfer.lock"
flock -n 8
sudo -v
sudo openssl x509 -in /opt/mpepo-ssl/letsencrypt/live/admin.mpepo.tech/fullchain.pem -checkend 305 -noout
[[ -z $(ss -H -ltn 'sport = :19444') ]]
status=$(sudo env LC_ALL=C ufw status)
[[ $status == "Status: active"* && $status != *19444* ]] || { echo 'Vérifier UFW et 19444'; exit 1; }
unit=mpepo-transfer-$$
rule=(allow proto tcp from 0.0.0.0/0 to any port 19444)
sudo systemd-run --unit="$unit" --on-active=320s --timer-property=AccuracySec=1s /usr/sbin/ufw --force delete "${rule[@]}"
cleanup(){
  if sudo -n ufw --force delete "${rule[@]}"; then
    sudo -n systemctl stop "$unit.timer" || true
  fi
  sudo -n ufw status
}
trap cleanup EXIT
trap 'exit 1' INT TERM HUP
sudo ufw "${rule[@]}" comment "Mpepo temporaire"
sudo /usr/bin/python3 -I -B transfer.py "${1:-tecno}"
