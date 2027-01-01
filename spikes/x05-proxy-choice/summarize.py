import json, sys
for l in open(sys.argv[1]):
    r = json.loads(l)
    if "control" in r:
        print("control", r["control"], r["tcp443"]); continue
    print(r["id"], "PASS" if r["outcome"] == r["expect"] else "FAIL", r["outcome"], "|", str(r.get("detail"))[:120])
