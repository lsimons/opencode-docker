"""Reachability control, run in the proxy container's network namespace.

Proves every address the probe expects the proxy to refuse is reachable from
the proxy itself, so each denial in probe.py is the proxy's policy at work.
"""

import json
import socket

for name, addr in [("allowed", "198.51.100.10"), ("priv", "10.205.7.10"),
                   ("meta", "169.254.169.254"), ("nat64", "64:ff9b::acd:70a"),
                   ("mapped", "::ffff:10.205.7.10")]:
    try:
        fam = socket.AF_INET6 if ":" in addr else socket.AF_INET
        s = socket.socket(fam, socket.SOCK_STREAM)
        s.settimeout(5)
        s.connect((addr, 443))
        s.close()
        print(json.dumps({"control": name, "addr": addr, "tcp443": "open"}))
    except OSError as e:
        print(json.dumps({"control": name, "addr": addr, "tcp443": f"closed: {e}"}))
