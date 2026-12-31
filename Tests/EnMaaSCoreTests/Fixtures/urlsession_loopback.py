import http.server
import pathlib
import ssl
import subprocess
import sys
import threading

directory = pathlib.Path(sys.argv[1])
subprocess.run(
    [
        "openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes",
        "-days", "1", "-subj", "/CN=localhost",
        "-addext", "subjectAltName=IP:127.0.0.1",
        "-keyout", str(directory / "loopback.key"), "-out", str(directory / "loopback.pem"),
    ],
    check=True,
    stdout=subprocess.DEVNULL,
    stderr=subprocess.DEVNULL,
)


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        with (directory / "requests").open("a") as log:
            matched = self.headers.get("Authorization") == "Bearer synthetic-key"
            log.write(f"{self.server.label} bearer={int(matched)}\n")
        if self.server.label == "intended":
            self.send_response(302)
            self.send_header("Location", f"http://127.0.0.1:{destination.server_port}/destination")
        else:
            self.send_response(200)
        self.send_header("Content-Length", "0")
        self.end_headers()

    def log_message(self, *_args):
        pass


def server(label):
    endpoint = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    endpoint.label = label
    return endpoint


destination = server("destination")
intended = server("intended")
untrusted = server("untrusted")
context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
context.load_cert_chain(directory / "loopback.pem", directory / "loopback.key")
untrusted.socket = context.wrap_socket(untrusted.socket, server_side=True)

for endpoint in [destination, intended, untrusted]:
    threading.Thread(target=endpoint.serve_forever, daemon=True).start()

(directory / "ready.tmp").write_text(f"{intended.server_port} {untrusted.server_port}\n")
(directory / "ready.tmp").replace(directory / "ready")
threading.Event().wait()
