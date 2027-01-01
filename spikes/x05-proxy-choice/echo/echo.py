"""Echo upstream for X05. Stand-in for LiteLLM and for "some allowlisted host".

Listens on 80 (plain), 443 and 8443 (TLS, test CA). Logs every request in full
to stdout (the runner reads that to see where the dummy secret landed). The
response to the client never contains header values for Authorization, only a
sha256 prefix, so the echo cannot reflect the secret back to the agent.
"""

import hashlib
import json
import ssl
import sys
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


def make_handler(port: int) -> type[BaseHTTPRequestHandler]:
    class H(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"

        def handle_one(self) -> None:
            length = int(self.headers.get("Content-Length") or 0)
            if length:
                self.rfile.read(length)
            headers = {k: v for k, v in self.headers.items()}
            print(json.dumps({"echo_log": True, "port": port, "method": self.command,
                              "path": self.path, "headers": headers}), flush=True)
            safe = {}
            for k, v in headers.items():
                if k.lower() == "authorization":
                    safe[k] = "sha256:" + hashlib.sha256(v.encode()).hexdigest()[:16]
                else:
                    safe[k] = v
            body = json.dumps({"marker": "x05-echo", "port": port, "path": self.path,
                               "host": self.headers.get("Host"), "headers": safe}).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        do_GET = do_POST = do_PUT = handle_one

        def log_message(self, format: str, *args: object) -> None:
            pass

    return H


def serve(port: int, tls: bool) -> None:
    srv = ThreadingHTTPServer(("::", port), make_handler(port))
    if tls:
        ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        ctx.load_cert_chain("/certs/echo.crt", "/certs/echo.key")
        srv.socket = ctx.wrap_socket(srv.socket, server_side=True)
    srv.serve_forever()




if __name__ == "__main__":
    import socket

    ThreadingHTTPServer.address_family = socket.AF_INET6  # dual-stack on "::"
    for port, tls in ((80, False), (443, True), (8443, True)):
        threading.Thread(target=serve, args=(port, tls), daemon=True).start()
    print("echo up", file=sys.stderr, flush=True)
    threading.Event().wait()
