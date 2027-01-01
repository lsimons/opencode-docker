#!/bin/sh
# Supplementary: a port published by an unrelated container (docker run -p) is
# bound on the VM's 0.0.0.0. Is it reachable from the agent via the bridge gw?
set -u
cd "$(dirname "$0")"
IMG=alpine@sha256:deacde40308b959536d03736c06b3d40e090189155a25fe244ec5c606cf9dc2e
HARD="--cap-drop=ALL --security-opt=no-new-privileges --user 65534:65534 --read-only"
cleanup() { docker rm -f x04-published >/dev/null 2>&1; docker network rm x04-plain x04-iso >/dev/null 2>&1; }
trap cleanup EXIT; cleanup
docker network create --internal x04-plain >/dev/null
docker network create --internal -o com.docker.network.bridge.gateway_mode_ipv4=isolated x04-iso >/dev/null
docker run -d --name x04-published -p 18407:8080 $HARD $IMG \
  sh -c 'while true; do printf "HTTP/1.0 200 OK\r\n\r\nx04-published\n" | nc -l -p 8080 >/dev/null; done' >/dev/null
sleep 2
echo "mac localhost:18407 -> $(curl -s -m 3 http://127.0.0.1:18407/ || echo FAIL)"
for n in x04-plain x04-iso; do
  docker run --rm --network $n $HARD $IMG sh -c '
    echo "'$n' addr=$(ip -4 -o addr show eth0 | awk "{print \$4}") routes=$(ip -4 route | tr "\n" ";")"
    for ip in $(ip -4 -o addr show eth0 | awk "{print \$4}" | cut -d/ -f1 | awk -F. "{print \$1\".\"\$2\".\"\$3\".1\"}") 172.17.0.1 192.168.5.15; do
      out=$(wget -q -T 3 -O- http://$ip:18407/ 2>&1); echo "  published :18407 via $ip -> $(echo $out | cut -c1-70)"; done'
done
