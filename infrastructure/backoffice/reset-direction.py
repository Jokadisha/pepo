"""Private VPS console only. Requires the enrolled authenticator."""
import os
import sys
from getpass import getpass
from pathlib import Path
from app.features.administration import auth as a


def reset(email):
    key = a.digest(email)
    db = a.store()
    user = db.get("office.staff", key)
    if not (user and user.get("email") == email and user.get("active")
            and user.get("role") == "Direction" and user.get("secret")):
        raise SystemExit("Compte Direction actif avec MFA requis.")
    pw = getpass("Nouveau mot de passe (15 à 128 caractères) : ")
    if not 15 <= len(pw) <= 128 or pw != getpass("Confirmer le mot de passe : "):
        raise SystemExit("Longueur ou confirmation incorrecte.")
    data = a.Login(email=email, password=pw)
    if a.password_hash(data, user["salt"]) == user["hash"]:
        raise SystemExit("Choisissez un mot de passe différent.")
    fields = a.password(data)
    otp = a.pyotp.TOTP(a.cipher().decrypt(user["secret"].encode()).decode())
    code = getpass("Code Mpepo de Google Authenticator (6 chiffres) : ").strip()
    a.throttle("office-code-" + key, 6, 300)
    now = int(a.time())
    if not (code.isascii() and code.isdigit() and len(code) == 6
            and otp.verify(code, for_time=now) and user.get("last", -1) < now // 30):
        a.audit(email, "Réinitialisation refusée MFA", key)
        raise SystemExit("Code invalide ou déjà utilisé. Aucun changement.")
    def update(current):
        if current != user:
            raise SystemExit("Compte modifié entre-temps. Recommencez.")
        return dict(current, **fields, last=now // 30, version=str(a.uuid4()))
    db.change("office.staff", key, update)
    a.audit(email, "Mot de passe Direction renouvelé via console et MFA", key)
    print("Mot de passe changé. Attendez le prochain code pour vous connecter.")


if __name__ == "__main__":
    if not sys.stdin.isatty() or not sys.stdout.isatty():
        raise SystemExit("Terminal privé interactif requis.")
    os.environ.update(MPEPO_STORE="local", MPEPO_DB="/data/holds.db",
                      OFFICE_KEY=Path("/run/config/office.key").read_text().strip())
    try:
        reset(input("E-mail Direction : ").strip().lower())
    except a.HTTPException as exc:
        raise SystemExit(exc.detail) from None
