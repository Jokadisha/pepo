"""SMTP submission over verified TLS, also used by the VPS setup script."""
import json
import os
import smtplib
import ssl
from email.message import EmailMessage
from getpass import getpass
from pathlib import Path
from tempfile import NamedTemporaryFile

CONFIG = Path("/run/config/smtp.json")


def submit(config, message=None):
    tls = ssl.create_default_context()
    implicit = config["port"] == 465
    transport = smtplib.SMTP_SSL if implicit else smtplib.SMTP
    with transport(config["host"], config["port"], timeout=12,
                   **({"context": tls} if implicit else {})) as client:
        if not implicit:
            client.starttls(context=tls)
        client.login(config["user"], config["password"])
        if message is not None:
            client.send_message(message)


def send_code(address, code):
    config = json.loads(CONFIG.read_text())
    message = EmailMessage()
    message["From"] = config["sender"]
    message["To"] = address
    message["Subject"] = "Votre code de vérification Mpepo"
    message.set_content(
        f"Votre code Mpepo est {code}. Il expire dans 5 minutes.\n"
        "Ne le communiquez à personne. Si vous n’avez pas demandé ce code, ignorez ce message."
    )
    submit(config, message)


if __name__ == "__main__":
    import sys
    os.umask(0o077)
    target = Path(sys.argv[1]) / "smtp.json"
    if target.exists() and "--replace" not in sys.argv:
        settings = json.loads(target.read_text())
    else:
        settings = {
            "host": input("Serveur SMTP du domaine Mpepo : ").strip(),
            "port": int(input("Port 465 (TLS) ou 587 (STARTTLS) : ").strip()),
            "sender": input("Adresse d’envoi Mpepo : ").strip(),
            "user": input("Identifiant SMTP : ").strip(),
            "password": getpass("Mot de passe SMTP : "),
        }
    if not all(settings.values()) or settings["port"] not in (465, 587) or "@" not in settings["sender"]:
        sys.exit("Configuration SMTP invalide")
    try:
        submit(settings)
    except (OSError, ValueError, smtplib.SMTPException):
        sys.exit("Connexion SMTP impossible. Vérifiez le serveur, le port et les identifiants.")
    with NamedTemporaryFile("w", dir=target.parent, delete=False) as out:
        json.dump(settings, out)
    os.replace(out.name, target)
    print("Authentification SMTP réussie.")
