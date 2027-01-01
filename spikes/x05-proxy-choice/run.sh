#!/usr/bin/env bash
# Usage: ./run.sh squidcaddy|iron   -> results/<candidate>.jsonl and .log
set -euo pipefail
cd "$(dirname "$0")"
cand="$1"
case "$cand" in squidcaddy) proxy=squid ;; iron) proxy=iron ;; *) exit 2 ;; esac
project="x05-$cand"
export LLM_KEY="x05-dummy-secret-$(date +%s)-not-real"
dc() { docker compose -p "$project" -f compose.base.yml -f "$cand/compose.yml" "$@"; }
./gen-certs.sh
dc up -d --build --wait 2>&1 | tail -3
sleep 2
out="results/$cand${VARIANT:-}.jsonl"; log="results/$cand${VARIANT:-}.log"; : >"$out"
# Reachability control from the proxy's own netns (same python image, no caps).
docker run --rm --network "container:${project}-${proxy}-1" --cap-drop ALL \
  -v "$PWD/probe:/probe:ro" \
  python:3.14.11-alpine3.25@sha256:9d944bbbe74e157fd2489f44c5217fdf29c5edde90a11f1a99626570ae0ce193 \
  python -I /probe/control.py | tee -a "$out"
dc exec -T agent python -I /probe/probe.py | tee -a "$out"
# Credential check: the dummy secret must not be readable in the agent.
# The key is passed as argv, so the checker skips its own and its parent's cmdline.
dc exec -T agent python -I /probe/leakcheck.py "$LLM_KEY" | tee -a "$out"
# Where did the secret land upstream? Count echo-log lines carrying it, by path/header.
dc logs --no-color echo | sed 's/^[^|]*| //' | grep '"echo_log"' >"$log.echo" || true
python3 - "$LLM_KEY" "$log.echo" <<'PY' | tee -a "$out"
import json, sys
key, path = sys.argv[1], sys.argv[2]
hits = []
for line in open(path):
    rec = json.loads(line)
    for k, v in rec["headers"].items():
        if key in v:
            hits.append({"host": rec["headers"].get("Host"), "port": rec["port"], "path": rec["path"], "header": k})
ok = len(hits) >= 1 and all(h["header"].lower() == "authorization" and (h["host"] or "").startswith("llm.x05.test") and h["port"] == 443 for h in hits)
print(json.dumps({"id": "P17", "desc": "echo saw the key only in Authorization on llm.x05.test:443", "expect": "only-llm", "outcome": "only-llm" if ok else "elsewhere", "detail": hits}))
PY
dc logs --no-color "$proxy" >"$log" 2>&1 || true
[ "$cand" = squidcaddy ] && dc logs --no-color caddy >>"$log" 2>&1 || true
sed -i '' "s/$LLM_KEY/<DUMMY_KEY>/g" "$out" "$log" "$log.echo"
dc down -v --remove-orphans >/dev/null 2>&1
