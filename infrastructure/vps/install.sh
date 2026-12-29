#!/usr/bin/env bash
set -euo pipefail
umask 077
cd "$(dirname "$0")/../.."
name=mpepo-search-pp
base=/opt/mpepo-search-pp
[[ $EUID != 0 && -t 0 ]] || { echo "Utiliser un compte SSH non root avec sudo et un terminal interactif."; exit 1; }
sudo -v
d() { sudo docker "$@"; }
d info >/dev/null
d ps --format 'table {{.Names}}\t{{.Status}}\t{{.Ports}}'
free -h
df -h /opt
mode=${1:-install}
image="$name:private"
if [[ $mode == repair ]]; then
  [[ -O "$base/run" && -w "$base/run" && -O "$base/travelport.json" && -r "$base/travelport.json" && ! -e "$base/run/api.sock" ]] || { echo "Configuration ou socket inattendu. Arrêt."; exit 1; }
  old=$(d container inspect --format '{{.Id}}' "$name")
  [[ $(d container inspect --format '{{.State.Status}} {{.Config.Image}}' "$old") == "exited $name:private" ]] || { echo "Reprise réservée au conteneur Mpepo initial arrêté."; exit 1; }
  d network inspect "$name" >/dev/null
  image="$name:repair-${old:0:12}"
elif [[ $mode != install ]]; then
  exit 2
elif sudo test -e "$base" || d container inspect "$name" >/dev/null 2>&1 || d network inspect "$name" >/dev/null 2>&1 || d image inspect "$name:private" >/dev/null 2>&1; then
  echo "Mpepo existe déjà. Arrêt sans remplacement."; exit 1
fi
[[ $(awk '/MemAvailable/{print $2}' /proc/meminfo) -ge 786432 && $(df -Pk /opt | awk 'END{print $4}') -ge 3145728 ]] || { echo "Ressources insuffisantes pour le déploiement."; exit 1; }
read -r -p "Opération $mode uniquement pour Mpepo sur $(hostname) ? Taper MPEPO : " ok
[[ $ok == MPEPO ]] || exit 1
d build --tag "$image" backend
d run --rm --network none --read-only --cap-drop ALL --user "$(id -u):$(id -g)" "$image" python -c 'import app.private_search'
if [[ $mode == repair ]]; then
  d rename "$old" "$name-before-${old:0:12}"
else
sudo mkdir -m 700 "$base"
sudo chown "$(id -u):$(id -g)" "$base"
mkdir -m 700 "$base/run"
python3 - "$base/travelport.json" <<'PY'
import getpass,json,sys,re
values={k:getpass.getpass("Travelport PP "+k+" : ") for k in ("CLIENT_ID","CLIENT_SECRET","USERNAME","PASSWORD","PCC")}
if not all(v.strip() for v in values.values()) or not re.fullmatch('[A-Za-z0-9]{4}[-_]1G',values['PCC']):
    sys.exit("Configuration incomplète ou PCC invalide")
with open(sys.argv[1],"x") as f:
    json.dump(values,f)
PY
d network create "$name" >/dev/null
fi
d run -d --name "$name" --network "$name" --user "$(id -u):$(id -g)" \
 --cpus 0.5 --memory 320m --pids-limit 80 --read-only --tmpfs /tmp:rw,nosuid,nodev,noexec,size=24m \
 --cap-drop ALL --security-opt no-new-privileges:true --restart on-failure:3 \
 --log-opt max-size=5m --log-opt max-file=2 \
 --mount "type=bind,source=$base/run,target=/run/mpepo" \
 --mount "type=bind,source=$base/travelport.json,target=/run/travelport.json,readonly" \
 "$image" python -m app.private_search
for i in {1..30}; do
  if curl -fs --unix-socket "$base/run/api.sock" http://localhost/health; then
    echo
    date_pp=$(date -u -d '+30 days' +%F)
    curl -sS --max-time 85 --unix-socket "$base/run/api.sock" -H 'Content-Type: application/json' \
      -d "{\"origin\":\"FIH\",\"destination\":\"FBM\",\"departure\":\"$date_pp\",\"adults\":1,\"cabin\":\"Economy\"}" \
      http://localhost/v1/flights/travelport/search | python3 -c '
import json,sys
try:
    rows=json.load(sys.stdin)
except ValueError:
    sys.exit("Recherche sans réponse JSON. Vérifier la connexion au service Mpepo.")
if isinstance(rows,dict):
    detail=rows.get("detail")
    sys.exit("API active, recherche échouée : "+(detail if isinstance(detail,str) else "requête invalide"))
if not isinstance(rows,list) or not all(isinstance(r,dict) and r.get("source")=="travelport_pp" for r in rows):
    sys.exit("Format de réponse inattendu")
print("Travelport PP FIH-FBM :",len(rows),"résultat(s)")'
    exit 0
  fi
  sleep 1
done
echo "Mpepo indisponible. Vérifier sudo docker logs --tail 30 mpepo-search-pp"
exit 1
