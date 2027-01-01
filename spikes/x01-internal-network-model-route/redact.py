"""Redact account data and the host DNS search domain from spike logs in place.

Usage: python3 -I redact.py <search-domain> logs/
"""
import pathlib, re, sys
domain, root = sys.argv[1], pathlib.Path(sys.argv[2])
key_hdr = re.compile(r'("X-Litellm-Key-[A-Za-z-]+":\[)"[^"]*"')
for p in root.rglob("*"):
    if not p.is_file():
        continue
    s = p.read_text(errors="surrogateescape")
    t = key_hdr.sub(r'\1"REDACTED"', s).replace(domain, "host-search-domain.example")
    if t != s:
        p.write_text(t, errors="surrogateescape")
        print("redacted", p)
