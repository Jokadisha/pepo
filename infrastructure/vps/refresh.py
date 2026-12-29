"""Run as the deployment owner on the VPS, never as root."""
import getpass
import json
import os
from pathlib import Path
import stat
import subprocess
import sys
import tempfile
import time
import warnings

BASE = Path("/opt/mpepo-search-pp")
NAME = "mpepo-search-pp"
PROBE = """
import json, os, ssl, sys, httpx
from app.features.flights.travelport import Travelport
try:
    for k,v in json.load(sys.stdin).items():
        os.environ["TRAVELPORT_"+k]=v
    with httpx.Client(verify=ssl.create_default_context(),trust_env=False,timeout=35) as client:
        Travelport(client).bearer()
except httpx.HTTPStatusError as e:
    print("OAuth HTTP",e.response.status_code)
    try:
        reason=e.response.json().get("error")
        if reason in ("invalid_client","invalid_grant","unauthorized_client"):
            print(reason)
    except Exception:
        pass
    sys.exit(1)
except Exception as e:
    print("OAuth:",type(e).__name__)
    sys.exit(1)
print("OAuth OK")
"""


def write_config(path, values):
    with tempfile.NamedTemporaryFile(mode="w", dir=path.parent, delete=False) as output:
        tmp = Path(output.name)
        try:
            json.dump(values, output)
            output.flush()
            os.fsync(output.fileno())
            os.replace(tmp, path)
        finally:
            tmp.unlink(missing_ok=True)


def main():
    path = BASE / "travelport.json"
    info = path.lstat()
    if (not sys.stdin.isatty() or os.getuid() == 0 or info.st_uid != os.getuid()
            or not stat.S_ISREG(info.st_mode) or stat.S_IMODE(info.st_mode) != 0o600):
        sys.exit("Utiliser le compte SSH de deploiement et un fichier prive 600.")
    old = json.loads(path.read_text())
    values = {"PCC": old["PCC"]}
    warnings.simplefilter("error", getpass.GetPassWarning)
    subprocess.run(["sudo", "-v"], check=True)
    for key in ("CLIENT_ID", "CLIENT_SECRET", "USERNAME", "PASSWORD"):
        value = getpass.getpass("Travelport PP " + key + " : ")
        if not value or value != value.strip():
            sys.exit("Champ vide ou espace en bordure. Aucun changement.")
        values[key] = value
    if values == old:
        sys.exit("Valeurs identiques a la configuration refusee. Verifier le compte PP.")
    docker = ["sudo", "-n", "docker"]
    result = subprocess.run(docker + ["exec", "-i", NAME, "python", "-c", PROBE],
                            input=json.dumps(values).encode())
    if result.returncode:
        sys.exit("Configuration conservee. Aucun redemarrage.")
    write_config(path, values)
    try:
        subprocess.run(docker + ["restart", NAME], check=True)
        for _ in range(25):
            if subprocess.run(["curl", "-fs", "--max-time", "2", "--unix-socket",
                               str(BASE / "run/api.sock"), "http://localhost/health"]).returncode == 0:
                print("\nAPI Mpepo disponible.")
                return
            time.sleep(1)
        raise RuntimeError("health")
    except (OSError, subprocess.SubprocessError, RuntimeError):
        write_config(path, old)
        subprocess.run(docker + ["restart", NAME])
        sys.exit("Echec de reprise. Ancienne configuration restauree sur disque.")


if __name__ == "__main__":
    main()
