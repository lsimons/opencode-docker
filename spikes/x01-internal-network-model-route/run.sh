#!/usr/bin/env bash
# Usage: run.sh <label> [extra env for opencode as KEY=VAL ...]
# Uses LITELLM_API_KEY from env (caller fetched it via op) or fetches the LiteLLM key from 1Password at run time into this process's
# env only. Never written to disk, never printed.
set -euo pipefail
cd "$(dirname "$0")"
label=$1; shift
if [ -z "${LITELLM_API_KEY:-}" ]; then
  cred_output=$(python3 "$HOME/.dotfiles/script/provider_credential.py" litellm)
  eval "$cred_output"
  LITELLM_API_KEY=$(OP_ACCOUNT="$PROVIDER_CREDENTIAL_OP_ACCOUNT" op read "$PROVIDER_CREDENTIAL_OP_REF")
fi
export LITELLM_API_KEY
mkdir -p "logs/$label"
docker compose down -v --remove-orphans >/dev/null 2>&1 || true
docker compose up -d caddy agent sniff >/dev/null 2>&1
sleep 2
envargs=()
for kv in "$@"; do envargs+=(-e "$kv"); done
start=$(date +%s)
set +e
timeout 45 docker compose exec -T ${envargs[@]+"${envargs[@]}"} agent \
  opencode run --standalone --print-logs --log-level debug "Reply with exactly the word PONG and nothing else." \
  >"logs/$label/opencode.stdout" 2>"logs/$label/opencode.stderr"
rc=$?
set -e
echo "exit=$rc seconds=$(( $(date +%s) - start ))" | tee "logs/$label/result.txt"
docker compose exec -T agent sh -c 'find ~ -maxdepth 4 | sort' >"logs/$label/home-tree.txt" 2>&1 || true
docker compose logs --no-color sniff >"logs/$label/sniff.log" 2>&1
docker compose logs --no-color caddy >"logs/$label/caddy.log" 2>&1
docker compose down -v --remove-orphans >/dev/null 2>&1
unset LITELLM_API_KEY
