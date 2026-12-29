"""Block sensitive filenames and private key headers without logging values."""
import re
import subprocess
from pathlib import Path

bad = []
for raw in subprocess.check_output(["git", "ls-files", "-z"]).split(b"\0"):
    if not raw:
        continue
    p = Path(raw.decode())
    if (p.name.lower() in {"smtp.json", "travelport.json", "key.properties", ".env", "operator"}
            or p.suffix.lower() in {".key", ".p12", ".keystore", ".jks", ".fernet", ".db"}
            or ".mpepo-backup" in p.parts):
        bad.append(p)
    elif p.is_file() and not p.is_symlink() and p.stat().st_size < 4_000_000:
        if re.search(rb"-----BEGIN (?:[A-Z0-9]+ )?PRIVATE KEY-----", p.read_bytes()):
            bad.append(p)
if bad:
    raise SystemExit("Fichiers interdits : " + ", ".join(map(str, bad)))
