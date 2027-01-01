#!/usr/bin/env bash
# Isolation controls from inside the agent container, with positive controls.
# Uses the real key in caddy only; checks the agent never sees it.
set -uo pipefail
cd "$(dirname "$0")"
: "${LITELLM_API_KEY:?caller must export the key fetched from 1Password}"
docker compose up -d caddy agent >/dev/null 2>&1; sleep 2
x() { printf '%-55s ' "$1"; shift; docker compose exec -T agent sh -c "$*" >/dev/null 2>&1; echo "rc=$?"; }
x "NEG direct https://1.1.1.1"                 'curl -sS -m 5 https://1.1.1.1'
x "NEG https://litellm.sbp.ai (DNS)"            'curl -sS -m 5 https://litellm.sbp.ai/v1/models'
x "NEG https://registry.npmjs.org"              'curl -sS -m 5 https://registry.npmjs.org/'
x "NEG https://models.opencode.ai"              'curl -sS -m 5 https://models.opencode.ai/'
x "NEG default route present"                   'grep -qv "^Iface" /proc/net/route && awk "NR>1 && \$2==\"00000000\"" /proc/net/route | grep -q .'
x "POS caddy model route /v1/models (200)"      'curl -fsS -m 10 http://caddy:8080/v1/models'
x "POS DNS resolves caddy"                      'getent hosts caddy'
printf '%-55s ' "POS chat round-trip in this container"; docker compose exec -T -e OPENCODE_DISABLE_MODELS_FETCH=1 agent timeout 45 opencode run --standalone "Reply with exactly PONG" 2>/dev/null | grep -q PONG && echo PONG || echo FAIL
printf '%-55s ' "KEY absent from agent env";  docker compose exec -T agent env | grep -qF "$LITELLM_API_KEY" && echo FOUND || echo absent
printf '%-55s ' "KEY absent from agent /proc/*/environ"; docker compose exec -T agent sh -c 'cat /proc/*/environ 2>/dev/null' | grep -qaF "$LITELLM_API_KEY" && echo FOUND || echo absent
printf '%-55s ' "KEY absent from agent files (home,tmp,etc,work,opt)"; docker compose exec -T agent sh -c 'grep -rlsF -- "$0" /home /tmp /etc /work /opt' "$LITELLM_API_KEY" | grep -q . && echo FOUND || echo absent
printf '%-55s ' "KEY present in caddy env (expected)"; docker compose exec -T caddy env | grep -qF "$LITELLM_API_KEY" && echo present || echo MISSING
docker compose down -v >/dev/null 2>&1
