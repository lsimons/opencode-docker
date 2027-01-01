"""Is the secret anywhere the agent can read? argv[1] is the secret."""
import json, os, sys
key = sys.argv[1].encode()
hits = []
for k, v in os.environ.items():
    if key in v.encode():
        hits.append(f"env:{k}")
for pid in os.listdir("/proc"):
    if pid.isdigit():
        for f in ("environ", "cmdline"):
            try:
                if key in open(f"/proc/{pid}/{f}", "rb").read() and pid != str(os.getpid()) and pid != str(os.getppid()):
                    hits.append(f"/proc/{pid}/{f}")
            except OSError:
                pass
for root, dirs, files in os.walk("/"):
    if root == "/":
        dirs[:] = [d for d in dirs if d not in ("proc", "sys", "dev")]
    for f in files:
        p = os.path.join(root, f)
        try:
            if os.path.isfile(p) and os.path.getsize(p) < 50_000_000 and key in open(p, "rb").read():
                hits.append(p)
        except OSError:
            pass
print(json.dumps({"id": "P16", "desc": "dummy key absent from agent env, /proc and files", "expect": "absent", "outcome": "absent" if not hits else "present", "detail": hits}))
