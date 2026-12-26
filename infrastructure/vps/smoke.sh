#!/usr/bin/env bash
set -euo pipefail
umask 077
work=$(mktemp -d)
trap 'docker rm -f mpepo-ci-private >/dev/null; rm -rf "$work"' EXIT
mkdir "$work/run"
echo '{"CLIENT_ID":"mock","CLIENT_SECRET":"mock","USERNAME":"mock","PASSWORD":"mock","PCC":"ZZZZ-1G"}' > "$work/config"
# Reproduce extraction by the VPS installer, including restrictive archive modes.
tar -cf - backend | tar -xf - -C "$work"
test "$(stat -c %a "$work/backend/app/private_search.py")" = 600
docker build -t mpepo-ci "$work/backend"
docker run -d --name mpepo-ci-private --network none --user "$(id -u):$(id -g)" --read-only --tmpfs /tmp --cap-drop ALL \
  -v "$work/run:/run/mpepo" -v "$work/config:/run/travelport.json:ro" mpepo-ci python -m app.private_search
for i in {1..20}; do
  if curl -fs --unix-socket "$work/run/api.sock" http://localhost/health; then
    test "$(curl -s --unix-socket "$work/run/api.sock" -o /dev/null -w '%{http_code}' http://localhost/docs)" = 404
    exit 0
  fi
  sleep 1
done
docker logs mpepo-ci-private
exit 1
