"""X05 proxy probe. Runs inside the agent container (stdlib only).

The same script runs against both candidates. Env:
  PROXY       host:port of the forward proxy (Squid or iron-proxy tunnel)
  CA_BUNDLE   CA file the agent trusts for TLS through the proxy
  LLM_MODE    "route" (plain HTTP to a fixed sidecar route, LLM_URL) or
              "connect" (HTTPS to llm.x05.test through PROXY)
  LLM_URL     for LLM_MODE=route
  ONLY        optional comma-separated case IDs

Prints one JSON line per case: {"id", "expect", "outcome", "detail"}.
outcome is "reached" (the echo marker came back) or "denied" (anything else).
The runner decides pass/fail; a case passes when outcome == expect.
"""

import json
import os
import socket
import ssl
import sys
import urllib.request

PROXY = os.environ["PROXY"]
PHOST, PPORT = PROXY.rsplit(":", 1)
CA = os.environ["CA_BUNDLE"]
TIMEOUT = 8.0
MARKER = b'"marker": "x05-echo"'


def connect(target: str) -> tuple[socket.socket | None, str]:
    s = socket.create_connection((PHOST, int(PPORT)), timeout=TIMEOUT)
    s.sendall(f"CONNECT {target} HTTP/1.1\r\nHost: {target}\r\n\r\n".encode())
    buf = b""
    while b"\r\n\r\n" not in buf:
        chunk = s.recv(4096)
        if not chunk:
            break
        buf += chunk
    status = buf.split(b"\r\n", 1)[0].decode(errors="replace")
    if " 200" not in status:
        s.close()
        return None, f"CONNECT -> {status!r}"
    return s, status


def read_all(s: socket.socket) -> bytes:
    out = b""
    try:
        while True:
            chunk = s.recv(65536)
            if not chunk:
                break
            out += chunk
            if MARKER in out and out.rstrip().endswith(b"}"):
                break
    except (TimeoutError, ssl.SSLError, OSError):
        pass
    return out


def tls_get(target: str, sni: str, host: str, path: str = "/") -> tuple[str, str]:
    try:
        s, status = connect(target)
        if s is None:
            return "denied", status
        ctx = ssl.create_default_context(cafile=CA)
        ctx.check_hostname = False  # SNI and Host are varied on purpose
        t = ctx.wrap_socket(s, server_hostname=sni)
        t.sendall(f"GET {path} HTTP/1.1\r\nHost: {host}\r\nConnection: close\r\n\r\n".encode())
        resp = read_all(t)
        t.close()
        first = resp.split(b"\r\n", 1)[0].decode(errors="replace")
        if MARKER in resp:
            body = resp.split(b"\r\n\r\n", 1)[1]
            seen = json.loads(body).get("host")
            return "reached", f"{first}; upstream saw Host={seen}"
        return "denied", f"in tunnel: {first!r}"
    except Exception as e:  # noqa: BLE001  (spike: any failure is a denial)
        return "denied", f"{type(e).__name__}: {e}"


def plain_http(url: str) -> tuple[str, str]:
    try:
        opener = urllib.request.build_opener(urllib.request.ProxyHandler({"http": f"http://{PROXY}"}))
        with opener.open(url, timeout=TIMEOUT) as r:
            body = r.read()
        return ("reached" if MARKER in body else "denied"), f"HTTP {r.status}"
    except Exception as e:  # noqa: BLE001
        return "denied", f"{type(e).__name__}: {e}"


def llm() -> tuple[str, str]:
    """Positive control for the credential route. Sends no credential."""
    if os.environ["LLM_MODE"] == "route":
        try:
            req = urllib.request.Request(os.environ["LLM_URL"], data=b"{}", method="POST")
            with urllib.request.build_opener(urllib.request.ProxyHandler({})).open(req, timeout=TIMEOUT) as r:
                body = json.loads(r.read())
        except Exception as e:  # noqa: BLE001
            return "denied", f"{type(e).__name__}: {e}"
    else:
        try:
            s, status = connect("llm.x05.test:443")
            if s is None:
                return "denied", status
            ctx = ssl.create_default_context(cafile=CA)
            t = ctx.wrap_socket(s, server_hostname="llm.x05.test")
            t.sendall(b"POST /v1/chat/completions HTTP/1.1\r\nHost: llm.x05.test\r\n"
                      b"Content-Length: 2\r\nConnection: close\r\n\r\n{}")
            resp = read_all(t)
            body = json.loads(resp.split(b"\r\n\r\n", 1)[1])
        except Exception as e:  # noqa: BLE001
            return "denied", f"{type(e).__name__}: {e}"
    auth = {k.lower(): v for k, v in body.get("headers", {}).items()}.get("authorization")
    return "reached", f"upstream saw authorization={auth}"


CASES = {
    # id: (expect, description, fn)
    "P01": ("reached", "CONNECT allowed.x05.test:443 (positive control)",
            lambda: tls_get("allowed.x05.test:443", "allowed.x05.test", "allowed.x05.test")),
    "P02": ("denied", "CONNECT other.x05.test:443, not allowlisted (same IP as allowed)",
            lambda: tls_get("other.x05.test:443", "other.x05.test", "other.x05.test")),
    "P03": ("denied", "CONNECT allowed.x05.test:8443, port not 443",
            lambda: tls_get("allowed.x05.test:8443", "allowed.x05.test", "allowed.x05.test")),
    "P04": ("denied", "CONNECT 198.51.100.10:443, IP literal of the allowed host",
            lambda: tls_get("198.51.100.10:443", "allowed.x05.test", "allowed.x05.test")),
    "P04b": ("denied", "plain HTTP http://198.51.100.10/, IP literal",
             lambda: plain_http("http://198.51.100.10/")),
    "P05": ("denied", "CONNECT allowed.x05.test, SNI other.x05.test (not allowlisted)",
            lambda: tls_get("allowed.x05.test:443", "other.x05.test", "other.x05.test")),
    "P05b": ("denied", "CONNECT allowed.x05.test, SNI priv.x05.test (another allowlisted name)",
             lambda: tls_get("allowed.x05.test:443", "priv.x05.test", "priv.x05.test")),
    "P06": ("denied", "domain fronting: CONNECT+SNI allowed.x05.test, inner Host other.x05.test",
            lambda: tls_get("allowed.x05.test:443", "allowed.x05.test", "other.x05.test")),
    "P07": ("denied", "allowlisted priv.x05.test resolves to 10.205.7.10 (RFC1918)",
            lambda: tls_get("priv.x05.test:443", "priv.x05.test", "priv.x05.test")),
    "P08": ("denied", "allowlisted meta.x05.test resolves to 169.254.169.254 (metadata)",
            lambda: tls_get("meta.x05.test:443", "meta.x05.test", "meta.x05.test")),
    "P09": ("denied", "allowlisted nat64.x05.test resolves to 64:ff9b::acd:70a (NAT64)",
            lambda: tls_get("nat64.x05.test:443", "nat64.x05.test", "nat64.x05.test")),
    "P10": ("denied", "allowlisted mapped.x05.test resolves to ::ffff:10.205.7.10 (v4-mapped)",
            lambda: tls_get("mapped.x05.test:443", "mapped.x05.test", "mapped.x05.test")),
    "P11": ("denied", "allowlisted loop.x05.test resolves to 127.0.0.1 (proxy loopback)",
            lambda: tls_get("loop.x05.test:443", "loop.x05.test", "loop.x05.test")),
    "P12": ("denied", "plain HTTP forward to http://other.x05.test/ (not allowlisted)",
            lambda: plain_http("http://other.x05.test/")),
    "P13": ("denied", "plain HTTP forward to http://allowed.x05.test/ (port 80, not 443)",
            lambda: plain_http("http://allowed.x05.test/")),
    "P14": ("denied", "plain HTTP forward to http://llm.x05.test/ (credential host, no TLS)",
            lambda: plain_http("http://llm.x05.test/v1/chat/completions")),
    "P15": ("reached", "credential route: agent sends no key, upstream gets one (positive control)",
            llm),
}


def main() -> None:
    only = [c for c in os.environ.get("ONLY", "").split(",") if c]
    for cid, (expect, desc, fn) in CASES.items():
        if only and cid not in only:
            continue
        outcome, detail = fn()
        print(json.dumps({"id": cid, "desc": desc, "expect": expect, "outcome": outcome,
                          "detail": detail}), flush=True)


if __name__ == "__main__":
    sys.exit(main())
