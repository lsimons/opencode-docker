#!/usr/bin/env bash
# X03: isolate the ~5s first-call delay on a persistent state volume.
VOL=${1:-x03-state}
r() { docker run --rm --user 1000:1000 --init --cap-drop ALL --security-opt no-new-privileges:true \
  -v x03-ws:/workspace -v "$VOL":/home/agent/.local --entrypoint bash x03-opencode:2.7.0 -c "$1"; }
t() { echo "cd /workspace; $2 s=\$(date +%s%N); $1 >/dev/null 2>&1; e=\$(date +%s%N); echo \$(( (e-s)/1000000 ))ms"; }
echo "default (stale service.json from prior container): $(r "$(t 'opencode session list')")"
echo "--standalone:                                      $(r "$(t 'opencode --standalone session list')")"
echo "default after rm service.json:                     $(r "$(t 'opencode session list' 'rm -f ~/.local/state/opencode/service.json;')")"
echo "stats default:                                     $(r "$(t 'opencode stats')")"
echo "stats --standalone:                                $(r "$(t 'opencode --standalone stats')")"
echo "run --standalone (free model):                     $(r "$(t "opencode --standalone run 'reply ok'")")"
echo "run default (free model):                          $(r "$(t "opencode run 'reply ok'")")"
echo "-- state dir after:"; r 'ls -la ~/.local/state/opencode; cat ~/.local/state/opencode/service.json'
