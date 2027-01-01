#!/usr/bin/env bash
# X03 throwaway: persistence across container restart and two concurrent
# sessions on one state volume. Uses its own volume x03-state-conc.
set -u
cd "$(dirname "$0")"
export COMPOSE_PROJECT_NAME=x03
OVR=compose.conc.yaml
cat >"$OVR" <<'EOF'
services:
  conc:
    extends: { file: compose.yaml, service: ro }
    volumes:
      - ws:/workspace
      - state-conc:/home/agent/.local
volumes:
  state-conc:
    name: x03-state-conc
EOF
C="docker compose -f compose.yaml -f $OVR"
docker volume rm x03-state-conc >/dev/null 2>&1

echo "== 1. persistence across container restart"
$C run --rm -T --entrypoint bash conc -c 'cd /workspace; opencode --standalone run --title persist-probe "reply ok" >/dev/null; opencode --standalone session list' 2>/dev/null
echo "-- new container, same volume:"
$C run --rm -T --entrypoint bash conc -c 'cd /workspace; opencode --standalone session list' 2>/dev/null

echo "== 2. two concurrent opencode serve on one volume"
$C run -d --name x03-conc-a --entrypoint bash conc -c 'cd /workspace; exec opencode serve --hostname 127.0.0.1 --port 4096' >/dev/null 2>&1
sleep 4
$C run -d --name x03-conc-b --entrypoint bash conc -c 'cd /workspace; exec opencode serve --hostname 127.0.0.1 --port 4096' >/dev/null 2>&1
sleep 4
for n in a b; do echo "-- $n: $(docker inspect -f '{{.State.Status}} exit={{.State.ExitCode}}' x03-conc-$n)"; docker logs x03-conc-$n 2>&1 | grep -v password | tail -5; done
echo "-- lock/service files on the volume:"
docker exec x03-conc-a bash -c 'find /home/agent/.local/state -type f | xargs -I{} sh -c "echo {}; cat {}; echo"'
echo "-- fuser-style: which pids hold the db (from a)"
docker exec x03-conc-a bash -c 'ls -l /proc/[0-9]*/fd 2>/dev/null | grep opencode.db'

echo "== 3. a second run while a is serving: writes from both containers"
$C run --rm -T --entrypoint bash conc -c 'cd /workspace; opencode --standalone run --title from-c "reply ok" >/dev/null; echo rc=$?; opencode --standalone session list' 2>&1 | grep -v Container
docker exec x03-conc-a bash -c 'cd /workspace; sqlite3 /home/agent/.local/share/opencode/opencode.db "pragma journal_mode; select count(*) from sqlite_master;"'
docker rm -f x03-conc-a x03-conc-b >/dev/null 2>&1

echo "== 4. can a launcher detect a live holder? flock on a lock file on the volume"
$C run -d --name x03-conc-a --entrypoint bash conc -c 'exec flock -n /home/agent/.local/ocd.lock sleep 30' >/dev/null 2>&1
sleep 2
$C run --rm -T --entrypoint bash conc -c 'flock -n /home/agent/.local/ocd.lock true; echo second-flock-rc=$?' 2>&1 | grep -v Container
docker rm -f x03-conc-a >/dev/null 2>&1
$C run --rm -T --entrypoint bash conc -c 'flock -n /home/agent/.local/ocd.lock true; echo after-holder-gone-rc=$?' 2>&1 | grep -v Container
echo "-- docker-side detection: containers using the volume"
docker ps -a --filter volume=x03-state-conc --format '{{.Names}} {{.Status}}'

rm -f "$OVR"
