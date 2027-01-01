"""One encrypted PKCS#12 download. No request logs, no secret in URLs."""
import os
import pwd
import secrets
import signal
import ssl
import stat
import sys
import time
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

HOST = "admin.mpepo.tech:19444"
FORM = b"""<!doctype html><html lang="fr"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Mpepo</title><h2>Mpepo Direction</h2>
<form method="post" action="/"><label>Code temporaire du terminal<br>
<input type="password" name="code" autocomplete="off" required minlength="32" maxlength="32" pattern="[a-f0-9]{32}"></label>
<p><button>Recevoir le certificat</button></p></form></html>"""


class Download(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def reply(self, status, data=b"", download=False):
        self.send_response(status)
        self.send_header("Cache-Control", "no-store")
        self.send_header("Referrer-Policy", "same-origin")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Content-Security-Policy", "default-src 'none'; form-action 'self'; frame-ancestors 'none'")
        if download:
            self.send_header("Content-Type", "application/x-pkcs12")
            self.send_header("Content-Disposition", f'attachment; filename="{self.server.filename}"')
        else:
            self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if self.path == "/" and self.headers.get("Host") == HOST:
            self.reply(200, FORM)
        else:
            self.reply(404)

    def do_POST(self):
        def deny(reason):
            print("Refus : " + reason, flush=True)
            self.reply(403, ("Mpepo : " + reason + ". Revenez au formulaire.").encode())

        if self.path != "/" or self.headers.get("Host") != HOST:
            return deny("Adresse incorrecte")
        if self.headers.get("Origin") != "https://" + HOST:
            return deny("Origine du formulaire non reconnue")
        if self.headers.get("Content-Length") != "37" or "Transfer-Encoding" in self.headers:
            return deny("Format incorrect, 32 caractères attendus")
        valid = secrets.compare_digest(self.rfile.read(37), self.server.expected)
        if time.monotonic() >= self.server.deadline or self.server.used:
            return deny("Code expiré ou déjà utilisé")
        if not valid:
            return deny("Code incorrect")
        self.server.used = True
        self.reply(200, self.server.bundle, True)


class Server(HTTPServer):
    def get_request(self):
        sock, addr = super().get_request()
        sock.settimeout(5)
        try:
            return self.context.wrap_socket(sock, server_side=True), addr
        except OSError:
            sock.close()
            raise

    def handle_error(self, request, client_address):
        pass


def main():
    live = Path("/opt/mpepo-ssl/letsencrypt/live/admin.mpepo.tech")
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.minimum_version = ssl.TLSVersion.TLSv1_2
    ctx.load_cert_chain(live / "fullchain.pem", live / "privkey.pem")
    user = pwd.getpwnam("nzila-admin")
    os.setgroups([])
    os.setgid(user.pw_gid)
    os.setuid(user.pw_uid)
    filename = "Mpepo-PC.p12" if sys.argv[1:] == ["pc"] else "TECNO.p12"
    path = Path(user.pw_dir) / ".mpepo-mtls" / filename
    with open(path, "rb", opener=lambda n, f: os.open(n, f | os.O_NOFOLLOW)) as f:
        s = os.fstat(f.fileno())
        if (not stat.S_ISREG(s.st_mode) or s.st_uid != os.getuid()
                or s.st_mode & 0o077 or not 0 < s.st_size < 65536):
            raise PermissionError("Vérifier le fichier PKCS12")
        bundle = f.read()
    with Server(("0.0.0.0", 19444), Download) as srv:
        srv.filename = filename
        srv.context = ctx
        srv.bundle = bundle
        srv.used = False
        srv.timeout = 1
        code = secrets.token_hex(16)
        srv.expected = b"code=" + code.encode()
        srv.deadline = time.monotonic() + 300
        signal.alarm(300)
        print("https://" + HOST + "/\nCode temporaire valable 5 minutes :\n" + code, flush=True)
        while not srv.used and time.monotonic() < srv.deadline:
            srv.handle_request()
        signal.alarm(0)
        print("Code consommé. Vérifier le téléchargement." if srv.used else "Expiré.")


if __name__ == "__main__":
    main()
