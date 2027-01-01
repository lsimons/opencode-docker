"""Extract DNS query names from tcpdump -A output (queries to 127.0.0.11)."""
import re, sys
names = {}
cur = None
for line in open(sys.argv[1], errors="replace"):
    line = line.split("| ", 1)[-1]
    if re.match(r"\d\d:\d\d:\d\d", line):
        cur = "q" if "> 127.0.0.11." in line and "UDP" in line else None
        continue
    if cur == "q":
        for m in re.findall(r"[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+", line):
            names[m] = names.get(m, 0) + 1
for n, c in sorted(names.items()):
    print(c, n)
