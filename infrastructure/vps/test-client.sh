#!/usr/bin/env bash
set -eu
tmp=$(mktemp -d)
cat > "$tmp/ssh" <<'MOCK'
#!/bin/bash
case "${!#}" in
  *localhost/health) printf '{"status":"ok"}\n200' ;;
  *localhost/v1/flights/travelport/search) grep -q FIH && printf '["FBM"]\n200' ;;
  *) exit 1 ;;
esac
MOCK
chmod +x "$tmp/ssh"
PATH="$tmp:$PATH" dart search.dart &
pid=$!
trap 'kill "$pid"; rm -rf "$tmp"' EXIT
url=http://127.0.0.1:18765
curl --retry 8 --retry-connrefused --retry-delay 1 -fsS "$url/health" | grep -q ok
curl -fsS -H 'Content-Type: application/json' -d '{"origin":"FIH"}' "$url/v1/flights/travelport/search" | grep -q FBM
test "$(curl -s -o /dev/null -w '%{http_code}' "$url/v1/bookings")" = 403
