#!/bin/sh
# Supplementary: IPv4-only internal networks, container IPv6 switched on via
# endpoint sysctl (a launcher/compose choice, not something the agent can do).
# Does the VM bridge's fe80:: address leak the VM over link-local?
set -u
cd "$(dirname "$0")"
IMG=alpine@sha256:deacde40308b959536d03736c06b3d40e090189155a25fe244ec5c606cf9dc2e
HARD="--cap-drop=ALL --security-opt=no-new-privileges --user 65534:65534 --read-only"
cleanup() { docker rm -f x04-vm-listener x04-keep-iso x04-keep-plain >/dev/null 2>&1; docker network rm x04-iso x04-plain >/dev/null 2>&1; }
trap cleanup EXIT; cleanup
docker network create --internal x04-plain >/dev/null
docker network create --internal -o com.docker.network.bridge.gateway_mode_ipv4=isolated x04-iso >/dev/null
docker run -d --name x04-vm-listener --network host $HARD $IMG \
  sh -c 'while true; do printf "HTTP/1.0 200 OK\r\n\r\nx04-vm-listener\n" | nc -l -p 18404 >/dev/null; done' >/dev/null
# keep a container on each network so the bridge is UP and has its fe80 address
for n in iso plain; do docker run -d --name x04-keep-$n --network x04-$n $HARD $IMG sleep 600 >/dev/null; done
sleep 2
br() { echo "br-$(docker network inspect -f '{{.Id}}' "$1" | cut -c1-12)"; }
for n in x04-plain x04-iso; do
  B=$(br $n); LL=$(rdctl shell ip -6 -o addr show "$B" scope link | awk '{print $4}' | cut -d/ -f1)
  echo "$n $B VM-bridge-ll=$LL"
  echo "== $n with endpoint sysctl disable_ipv6=0 =="
  docker run --rm $HARD \
    --network "name=$n,driver-opt=com.docker.network.endpoint.sysctls=net.ipv6.conf.IFNAME.disable_ipv6=0" \
    -v "$PWD/probe6.sh:/probe6.sh:ro" $IMG sh /probe6.sh "" "$LL" 2>&1
  echo "== $n default (no sysctl), direct to VM bridge LL =="
  docker run --rm $HARD --network "$n" -v "$PWD/probe6.sh:/probe6.sh:ro" $IMG sh /probe6.sh "" "$LL" 2>&1
done
