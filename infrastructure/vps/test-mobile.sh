#!/usr/bin/env bash
set -euo pipefail
# Disposable GitHub runner only. No external provider requests.
[[ ${GITHUB_ACTIONS:-} == true ]]
root=$PWD
tmp=$(mktemp -d)
trap 'docker rm -f mpepo-ci-tls >/dev/null; rm -rf "$tmp"' EXIT
cd "$tmp"
mkdir socket data
bash "$root/infrastructure/vps/certs.sh" 127.0.0.1
echo '{"CLIENT_ID":"mock","CLIENT_SECRET":"mock","USERNAME":"mock","PASSWORD":"mock","PCC":"ZZZZ-1G"}' > credentials
docker run -d --name mpepo-ci-tls --network none --user "$(id -u):$(id -g)" --read-only --tmpfs /tmp --cap-drop ALL \
  -v "$tmp/socket:/socket" -v "$tmp/data:/data" -v "$tmp/config:/run/config:ro" \
  -v "$tmp/credentials:/run/travelport.json:ro" mpepo-ci python -m app.mobile_pp
for i in {1..20}; do
  [[ -S socket/api.sock ]] && break
  sleep 1
done
test -S socket/api.sock || { docker logs mpepo-ci-tls; exit 1; }
sudo systemd-socket-activate -l 127.0.0.1:18443 -- /usr/lib/systemd/systemd-socket-proxyd --connections-max=32 "$tmp/socket/api.sock" &
sleep 1
url=https://127.0.0.1:18443
test "$(curl --cacert ca.pem -sS -o /dev/null -w '%{http_code}' "$url/health")" = 401
printf 'Authorization: Bearer %s\n' "$(cat config/operator)" | curl --cacert ca.pem -fsS -H @- "$url/v1/flights/travelport/capabilities" | grep -F '"accounts":true'
