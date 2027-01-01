#!/usr/bin/env bash
# Start each candidate with an empty or broken policy. Fail closed means the
# proxy exits, or it runs and every probe is denied.
set -uo pipefail
cd "$(dirname "$0")"
export LLM_KEY=x05-dummy-failclosed
out=results/failclosed.jsonl; : >"$out"
try() { # name candidate service VAR=path probe-cases
  local name=$1 cand=$2 svc=$3 var=$4 cases=$5 project="x05-$2"
  dc() { env "$var" docker compose -p "$project" -f compose.base.yml -f "$cand/compose.yml" "$@"; }
  dc up -d --build >/dev/null 2>&1; sleep 6
  local state code logs
  state=$(docker inspect -f '{{.State.Status}}' "${project}-${svc}-1" 2>/dev/null)
  code=$(docker inspect -f '{{.State.ExitCode}}' "${project}-${svc}-1" 2>/dev/null)
  logs=$(docker logs "${project}-${svc}-1" 2>&1 | grep -iv '^\s*$' | grep -i 'error\|fatal\|FATAL\|bungled\|unknown\|not found\|field' | head -2 | tr '"\n' "' " | cut -c1-300)
  local probes="[]"
  if [ "$state" = running ]; then
    probes=$(dc exec -T -e ONLY="$cases" agent python -I /probe/probe.py | python3 -c 'import sys,json; print(json.dumps([{k:r[k] for k in ("id","expect","outcome")} for r in map(json.loads,sys.stdin)]))')
  fi
  printf '{"variant":"%s","proxy_state":"%s","exit_code":%s,"log":"%s","probes":%s}\n' "$name" "$state" "${code:-null}" "$logs" "$probes" | tee -a "$out"
  dc down -v --remove-orphans >/dev/null 2>&1
}
C=P01,P02,P07,P12,P13
try squid-empty        squidcaddy squid SQUID_CONF=./failclosed/empty.conf "$C"
try squid-invalid      squidcaddy squid SQUID_CONF=./failclosed/squid-invalid.conf "$C"
try squid-noaccess     squidcaddy squid SQUID_CONF=./failclosed/squid-noaccess.conf "$C"
try caddy-empty        squidcaddy caddy CADDY_CONF=./failclosed/empty.conf P15
try caddy-invalid      squidcaddy caddy CADDY_CONF=./failclosed/caddy-invalid.Caddyfile P15
try iron-empty         iron iron IRON_CONF=./failclosed/empty.conf "$C"
try iron-invalid       iron iron IRON_CONF=./failclosed/iron-invalid.yaml "$C"
try iron-unknownkey    iron iron IRON_CONF=./failclosed/iron-unknownkey.yaml "$C"
try iron-notransforms  iron iron IRON_CONF=./failclosed/iron-notransforms.yaml "$C"
try iron-emptyallowlist iron iron IRON_CONF=./failclosed/iron-emptyallowlist.yaml "$C"
try iron-transforms-emptylist iron iron IRON_CONF=./failclosed/iron-transforms-emptylist.yaml "$C"
try iron-typo-transform iron iron IRON_CONF=./failclosed/iron-typo-transform.yaml "$C"
try iron-typo-field    iron iron IRON_CONF=./failclosed/iron-typo-field.yaml "$C"
